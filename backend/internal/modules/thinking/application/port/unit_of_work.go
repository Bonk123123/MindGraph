package port

import (
	"context"
	"errors"

	"github.com/google/uuid"

	cluster "MindGraph/internal/modules/clustering/application/contract"
	semanticapp "MindGraph/internal/modules/thinking/application/semantics"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	jobdomain "MindGraph/internal/modules/thinking/domain/job"
	semantic "MindGraph/internal/modules/thinking/domain/semantic/entity"
)

var ErrOutdatedEntry = errors.New("outdated entry version")

type AssignCluster func(context.Context, cluster.Assignment, []cluster.Decision) error

type ExtractionFinalizer interface {
	SaveExtraction(ctx context.Context, job *jobdomain.ProcessingJob, thoughts []*thought.Thought, embeddings []semantic.ThoughtEmbedding) error
	CancelExtraction(ctx context.Context, job *jobdomain.ProcessingJob) error
}

type ExtractionWrites struct {
	LockEntryVersion func(context.Context, uuid.UUID, uuid.UUID) (int, error)
	VerifyOwnership  func(context.Context, *jobdomain.ProcessingJob) error
	SaveThoughts     func(context.Context, []*thought.Thought) error
	SaveEmbeddings   func(context.Context, []semantic.ThoughtEmbedding) error
	Relations        semanticapp.RelationCandidates
	RelationPolicy   semantic.RelationPolicy
	AssignCluster    AssignCluster
	RefreshGraph     func(context.Context, uuid.UUID) error
	CompleteJob      func(context.Context, uuid.UUID, uuid.UUID) error
}

type ExtractionTransactions interface {
	WithinExtraction(context.Context, uuid.UUID, func(ExtractionWrites) error) error
	Cancel(context.Context, uuid.UUID, uuid.UUID) error
}
