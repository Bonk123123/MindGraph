package command

import (
	"context"
	"errors"
	"fmt"

	"MindGraph/internal/modules/thinking/application/port"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	jobdomain "MindGraph/internal/modules/thinking/domain/job"
	"MindGraph/internal/modules/thinking/domain/valueobject"
)

type ExtractThoughtsHandler struct {
	entries     port.EntryReader
	analyzer    port.ThoughtAnalyzer
	embedder    port.ThoughtEmbedder
	finalizer   port.ExtractionFinalizer
	maxThoughts int
}

func NewExtractThoughtsHandler(
	entries port.EntryReader,
	analyzer port.ThoughtAnalyzer,
	embedder port.ThoughtEmbedder,
	finalizer port.ExtractionFinalizer,
	maxThoughts int,
) *ExtractThoughtsHandler {
	return &ExtractThoughtsHandler{entries: entries, analyzer: analyzer, embedder: embedder, finalizer: finalizer, maxThoughts: maxThoughts}
}

func (h *ExtractThoughtsHandler) Execute(ctx context.Context, job *jobdomain.ProcessingJob) error {
	if job.LockToken == nil {
		return jobdomain.ErrNoLockToken
	}
	entry, err := h.entries.Source(ctx, job.UserID, job.EntryID)
	if err != nil {
		return fmt.Errorf("load entry: %w", err)
	}
	if entry.Version != job.EntryVersion {
		return h.finalizer.CancelExtraction(ctx, job)
	}

	extracted, err := h.analyzer.Extract(ctx, entry.Content)
	if err != nil {
		return err
	}
	if len(extracted) > h.maxThoughts {
		return errors.New("extracted thought limit exceeded")
	}
	thoughts := make([]*thought.Thought, 0, len(extracted))
	for index, item := range extracted {
		span, err := valueobject.LocateExtractedSource(entry.Content, item.SourceText, entry.Version)
		if err != nil {
			return fmt.Errorf("thought %d: %w", index+1, err)
		}
		candidate, err := thought.NewAIThought(job.UserID, job.EntryID, item.Title, item.Content, thought.ThoughtType(item.Type), span)
		if err != nil {
			return fmt.Errorf("thought %d: %w", index+1, err)
		}
		thoughts = append(thoughts, candidate)
	}

	embeddings, err := h.embedder.EmbedThoughts(ctx, thoughts)
	if err != nil {
		return fmt.Errorf("embed extracted thoughts: %w", err)
	}
	err = h.finalizer.SaveExtraction(ctx, job, thoughts, embeddings)
	if errors.Is(err, port.ErrOutdatedEntry) {
		return h.finalizer.CancelExtraction(ctx, job)
	}
	return err
}
