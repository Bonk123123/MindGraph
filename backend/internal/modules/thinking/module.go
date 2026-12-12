package thinking

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/application/command"
	"MindGraph/internal/modules/thinking/application/port"
	semantics "MindGraph/internal/modules/thinking/application/semantics"
	thoughts "MindGraph/internal/modules/thinking/application/thoughts"
	"MindGraph/internal/modules/thinking/infrastructure/postgres"
	platform "MindGraph/internal/platform/postgres"
)

func NewThoughts(db platform.DBTX, entries port.EntryReader, within thoughts.WriteScope) *thoughts.Service {
	return thoughts.NewService(entries, postgres.NewThoughtRepository(db), within)
}

func NewSearch(db platform.DBTX, embed semantics.QueryEmbedding) *semantics.Search {
	return semantics.NewSearch(postgres.NewThoughtRepository(db), embed)
}

func NewThoughtWrites(db platform.DBTX, verify func(context.Context, uuid.UUID, uuid.UUID, int) (bool, error), refresh func(context.Context, uuid.UUID) error) thoughts.Writes {
	return thoughts.Writes{
		Thoughts:      postgres.NewThoughtRepository(db),
		VerifyVersion: verify,
		InvalidateText: func(ctx context.Context, userID, thoughtID uuid.UUID) error {
			if err := postgres.NewThoughtEmbeddingRepository(db).Delete(ctx, thoughtID); err != nil {
				return err
			}
			return postgres.NewRelationRepository(db).DeleteGeneratedByThought(ctx, userID, thoughtID)
		},
		RefreshGraph: refresh,
	}
}

func NewRelations(db platform.DBTX, within semantics.RelationWriteScope) *semantics.Relations {
	return semantics.NewRelations(postgres.NewRelationStore(db), within)
}

func NewRelationWrites(db platform.DBTX, refresh func(context.Context, uuid.UUID) error) semantics.RelationWrites {
	return semantics.RelationWrites{Store: postgres.NewRelationStore(db), RefreshGraph: refresh}
}

func NewExtractionScheduler(db platform.DBTX, maxAttempts int) func(context.Context, uuid.UUID, uuid.UUID, int) error {
	jobs := postgres.NewJobRepository(db)
	return func(ctx context.Context, userID, entryID uuid.UUID, version int) error {
		return command.ScheduleExtraction(ctx, jobs.Create, userID, entryID, version, maxAttempts)
	}
}

func EntryDraftDiscarder(db platform.DBTX) func(context.Context, uuid.UUID, uuid.UUID, int) error {
	return postgres.NewThoughtRepository(db).DiscardEntryDrafts
}

func EntryJobsLocker(db platform.DBTX) func(context.Context, uuid.UUID, uuid.UUID) error {
	return postgres.NewJobRepository(db).LockEntryJobs
}

func NewRetryWrites(db platform.DBTX, entries port.EntryReader, maxAttempts int) command.RetryWrites {
	jobs := postgres.NewJobRepository(db)
	return command.RetryWrites{
		Entries: entries,
		Reset: func(ctx context.Context, userID, entryID uuid.UUID, version int) (bool, error) {
			return jobs.ResetFailedExtraction(ctx, userID, entryID, version, maxAttempts)
		},
	}
}

func NewExtractionWrites(
	db platform.DBTX,
	lockEntry func(context.Context, uuid.UUID, uuid.UUID) (int, error),
	assign port.AssignCluster,
	refresh func(context.Context, uuid.UUID) error,
) port.ExtractionWrites {
	jobs := postgres.NewJobRepository(db)
	return port.ExtractionWrites{
		LockEntryVersion: lockEntry,
		VerifyOwnership:  jobs.VerifyOwnership,
		SaveThoughts:     postgres.NewThoughtRepository(db).SaveAll,
		SaveEmbeddings:   postgres.NewThoughtEmbeddingRepository(db).SaveAll,
		Relations:        postgres.NewRelationRepository(db),
		AssignCluster:    assign,
		RefreshGraph:     refresh,
		CompleteJob:      jobs.Complete,
	}
}
