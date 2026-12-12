package service

import (
	"context"
	"errors"
	"fmt"
	"slices"

	"github.com/google/uuid"

	cluster "MindGraph/internal/modules/clustering/application/contract"
	"MindGraph/internal/modules/thinking/application/port"
	semantic "MindGraph/internal/modules/thinking/application/semantics"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	jobdomain "MindGraph/internal/modules/thinking/domain/job"
	embedding "MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type Extraction struct {
	tx       port.ExtractionTransactions
	analyzer ClusterAnalyzer
}

type ClusterAnalyzer interface {
	Analyze(context.Context, []cluster.Candidate) (cluster.Analysis, error)
}

func NewExtraction(tx port.ExtractionTransactions, analyzer ClusterAnalyzer) *Extraction {
	return &Extraction{tx: tx, analyzer: analyzer}
}

func (s *Extraction) SaveExtraction(ctx context.Context, job *jobdomain.ProcessingJob, thoughts []*thought.Thought, embeddings []embedding.ThoughtEmbedding) error {
	if job.LockToken == nil {
		return jobdomain.ErrNoLockToken
	}
	byID, ids, err := indexExtraction(job, thoughts, embeddings)
	if err != nil {
		return err
	}
	var decisions []cluster.Decision
	for {
		if err := ctx.Err(); err != nil {
			return err
		}
		err := s.tx.WithinExtraction(ctx, job.UserID, func(writes port.ExtractionWrites) error {
			// Job transitions lock the job before synchronizing the entry.
			if err := writes.VerifyOwnership(ctx, job); err != nil {
				return err
			}
			version, err := writes.LockEntryVersion(ctx, job.UserID, job.EntryID)
			if err != nil {
				return err
			}
			if version != job.EntryVersion {
				return port.ErrOutdatedEntry
			}
			if err := writes.SaveThoughts(ctx, thoughts); err != nil {
				return err
			}
			if err := writes.SaveEmbeddings(ctx, embeddings); err != nil {
				return err
			}
			for _, row := range embeddings {
				t := byID[row.ThoughtID]
				input := cluster.Assignment{
					UserID: job.UserID, Thought: cluster.Candidate{ID: t.ID, Title: t.Title, Content: t.Content},
					Model: row.Embedding.Model, Embedding: row.Embedding.Vector,
				}
				if err := writes.AssignCluster(ctx, input, decisions); err != nil {
					return fmt.Errorf("cluster thought %s: %w", row.ThoughtID, err)
				}
			}
			if err := semantic.RelateEmbeddings(ctx, writes.Relations, job.UserID, ids, writes.RelationPolicy); err != nil {
				return err
			}
			if err := writes.RefreshGraph(ctx, job.UserID); err != nil {
				return err
			}
			return writes.CompleteJob(ctx, job.ID, *job.LockToken)
		})
		var pending *cluster.AnalysisRequired
		if !errors.As(err, &pending) {
			return err
		}

		// The transaction rolled back. Analyze without holding a connection or locks.
		// A later transaction reuses the result only for the same ordered candidates.
		analysis, err := s.analyzer.Analyze(ctx, slices.Clone(pending.Candidates))
		if err != nil {
			return fmt.Errorf("analyze potential cluster: %w", err)
		}
		decisions = append(decisions, cluster.Decision{Candidates: pending.Candidates, Analysis: analysis})
	}
}

func (s *Extraction) CancelExtraction(ctx context.Context, job *jobdomain.ProcessingJob) error {
	if job.LockToken == nil {
		return jobdomain.ErrNoLockToken
	}
	return s.tx.Cancel(ctx, job.ID, *job.LockToken)
}

func indexExtraction(job *jobdomain.ProcessingJob, thoughts []*thought.Thought, embeddings []embedding.ThoughtEmbedding) (map[uuid.UUID]*thought.Thought, []uuid.UUID, error) {
	if len(thoughts) != len(embeddings) {
		return nil, nil, errors.New("extraction must have one embedding per thought")
	}
	byID := make(map[uuid.UUID]*thought.Thought, len(thoughts))
	for _, value := range thoughts {
		if value == nil || value.ID == uuid.Nil || value.UserID != job.UserID || value.EntryID != job.EntryID ||
			value.SourceSpan.EntryVersion != job.EntryVersion || byID[value.ID] != nil {
			return nil, nil, errors.New("invalid or duplicate thought in extraction")
		}
		byID[value.ID] = value
	}
	ids := make([]uuid.UUID, len(embeddings))
	seen := make(map[uuid.UUID]bool, len(embeddings))
	for i, row := range embeddings {
		if byID[row.ThoughtID] == nil || seen[row.ThoughtID] {
			return nil, nil, errors.New("invalid or duplicate embedding in extraction")
		}
		ids[i] = row.ThoughtID
		seen[row.ThoughtID] = true
	}
	return byID, ids, nil
}
