package application

import (
	"context"
	"errors"
	"slices"
	"testing"

	"github.com/google/uuid"

	"MindGraph/internal/modules/clustering/application/contract"
)

func TestChangedCandidateRequiresNewAnalysis(t *testing.T) {
	first := contract.Candidate{ID: uuid.New(), Title: "first"}
	second := contract.Candidate{ID: uuid.New(), Title: "second"}
	input := contract.Assignment{Thought: contract.Candidate{ID: uuid.New(), Title: "third"}}
	previous := []contract.Candidate{first, second, input.Thought}
	second.Title = "edited"
	scenario := NewClusterThoughts(noExistingCluster{}, candidateList{rows: []contract.Candidate{first, second}},
		AssignmentSettings{MinClusterSimilarity: 0.75, MinCandidateSimilarity: 0.70, MinThoughts: 3})
	err := scenario.Execute(t.Context(), input, []contract.Decision{{
		Candidates: previous,
		Analysis:   contract.Analysis{ShouldCreate: true, Title: "theme", Description: "common theme"},
	}})
	var need *contract.AnalysisRequired
	if !errors.As(err, &need) || !slices.Equal(need.Candidates, []contract.Candidate{first, second, input.Thought}) {
		t.Fatalf("expected analysis for the current candidate set, got %v", err)
	}
}

type noExistingCluster struct{ Repository }

func (noExistingCluster) IsClustered(context.Context, uuid.UUID, uuid.UUID) (bool, error) {
	return false, nil
}

func (noExistingCluster) FindNearest(context.Context, uuid.UUID, string, []float32, float64) (*Match, error) {
	return nil, nil
}

type candidateList struct {
	CandidateReader
	rows []contract.Candidate
}

func (c candidateList) FindUnclusteredSimilar(context.Context, contract.Assignment, float64) ([]contract.Candidate, error) {
	return slices.Clone(c.rows), nil
}
