package contract

import "github.com/google/uuid"

type Candidate struct {
	ID      uuid.UUID
	Title   string
	Content string
}

type Assignment struct {
	UserID    uuid.UUID
	Thought   Candidate
	Model     string
	Embedding []float32
}

type Analysis struct {
	ShouldCreate bool
	Title        string
	Description  string
}

type Decision struct {
	Candidates []Candidate
	Analysis   Analysis
}

type AnalysisRequired struct {
	Candidates []Candidate
}

func (*AnalysisRequired) Error() string { return "cluster analysis required" }
