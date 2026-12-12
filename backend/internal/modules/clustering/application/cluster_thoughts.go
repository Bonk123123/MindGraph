package application

import (
	"context"
	"fmt"
	"slices"

	"github.com/google/uuid"

	"MindGraph/internal/modules/clustering/application/contract"
	"MindGraph/internal/modules/clustering/domain/entity"
)

type Match struct {
	ID         uuid.UUID
	Similarity float64
}

type Repository interface {
	IsClustered(ctx context.Context, userID, thoughtID uuid.UUID) (bool, error)
	FindNearest(ctx context.Context, userID uuid.UUID, model string, vector []float32, minSimilarity float64) (*Match, error)
	Assign(ctx context.Context, userID, thoughtID uuid.UUID, match Match) error
	Create(ctx context.Context, userID uuid.UUID, model string, result entity.Analysis, metrics Metrics) error
}

type CandidateReader interface {
	FindUnclusteredSimilar(context.Context, contract.Assignment, float64) ([]contract.Candidate, error)
	MeasureCluster(context.Context, uuid.UUID, []uuid.UUID) (Metrics, error)
}

type Metrics struct {
	Centroid  []float32
	Thoughts  []uuid.UUID
	Relevance []float64
}

type ClusterThoughts struct {
	repo       Repository
	candidates CandidateReader
	settings   AssignmentSettings
}

type AssignmentSettings struct {
	MinClusterSimilarity   float64
	MinCandidateSimilarity float64
	MinThoughts            int
}

func NewClusterThoughts(repo Repository, candidates CandidateReader, settings AssignmentSettings) *ClusterThoughts {
	return &ClusterThoughts{repo: repo, candidates: candidates, settings: settings}
}

func (s *ClusterThoughts) Execute(ctx context.Context, input contract.Assignment, decisions []contract.Decision) error {
	clustered, err := s.repo.IsClustered(ctx, input.UserID, input.Thought.ID)
	if err != nil {
		return fmt.Errorf("check thought membership: %w", err)
	}
	if clustered {
		return nil
	}

	match, err := s.repo.FindNearest(ctx, input.UserID, input.Model, input.Embedding, s.settings.MinClusterSimilarity)
	if err != nil {
		return fmt.Errorf("find nearest cluster: %w", err)
	}
	if match != nil {
		if err := s.repo.Assign(ctx, input.UserID, input.Thought.ID, *match); err != nil {
			return fmt.Errorf("assign thought to cluster: %w", err)
		}
		return nil
	}

	candidates, err := s.candidates.FindUnclusteredSimilar(ctx, input, s.settings.MinCandidateSimilarity)
	if err != nil {
		return fmt.Errorf("find unclustered thoughts: %w", err)
	}
	if len(candidates)+1 < s.settings.MinThoughts {
		return nil
	}
	candidates = append(candidates, input.Thought)

	for _, decision := range decisions {
		if slices.Equal(decision.Candidates, candidates) {
			return s.applyDecision(ctx, input, candidates, decision.Analysis)
		}
	}
	return &contract.AnalysisRequired{Candidates: candidates}
}

func (s *ClusterThoughts) applyDecision(ctx context.Context, input contract.Assignment, candidates []contract.Candidate, decision contract.Analysis) error {
	result, err := entity.Analysis(decision).Normalize()
	if err != nil {
		return fmt.Errorf("validate cluster analysis: %w", err)
	}
	if !result.ShouldCreate {
		return nil
	}
	ids := make([]uuid.UUID, len(candidates))
	for i, candidate := range candidates {
		ids[i] = candidate.ID
	}
	metrics, err := s.candidates.MeasureCluster(ctx, input.UserID, ids)
	if err != nil {
		return fmt.Errorf("measure cluster candidates: %w", err)
	}
	if err := s.repo.Create(ctx, input.UserID, input.Model, result, metrics); err != nil {
		return fmt.Errorf("create cluster: %w", err)
	}
	return nil
}
