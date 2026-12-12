package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/modules/journal"
	"MindGraph/internal/modules/journal/application/command"
	"MindGraph/internal/modules/journal/application/port"
	"MindGraph/internal/modules/thinking"
	thinkingcommand "MindGraph/internal/modules/thinking/application/command"
)

type EntryStore struct {
	pool *pgxpool.Pool
}

func EntryMutations(pool *pgxpool.Pool) command.MutationScope {
	return func(ctx context.Context, userID uuid.UUID, run func(command.Mutation) error) error {
		return withGraphLock(ctx, pool, userID, func(tx pgx.Tx) error {
			writes := journal.NewEntryMutation(tx)
			deleteEntry := writes.Delete
			lockJobs := thinking.EntryJobsLocker(tx)
			writes.Delete = func(ctx context.Context, userID, entryID uuid.UUID) error {
				// The status trigger acquires the entry lock after the job lock.
				if err := lockJobs(ctx, userID, entryID); err != nil {
					return err
				}
				return deleteEntry(ctx, userID, entryID)
			}
			writes.ScheduleExtraction = func(ctx context.Context, userID, entryID uuid.UUID, version int) error {
				cfg, err := config.LoadRuntime(ctx, tx)
				if err != nil {
					return err
				}
				return thinking.NewExtractionScheduler(tx, cfg.Worker.MaxAttempts)(ctx, userID, entryID, version)
			}
			writes.DiscardDrafts = thinking.EntryDraftDiscarder(tx)
			writes.RefreshGraph = func(ctx context.Context, userID uuid.UUID) error { return refreshGraph(ctx, tx, userID) }
			return run(writes)
		})
	}
}

func EntryRetries(pool *pgxpool.Pool) thinkingcommand.RetryScope {
	return func(ctx context.Context, userID uuid.UUID, run func(thinkingcommand.RetryWrites) error) error {
		return withGraphLock(ctx, pool, userID, func(tx pgx.Tx) error {
			cfg, err := config.LoadRuntime(ctx, tx)
			if err != nil {
				return err
			}
			return run(thinking.NewRetryWrites(tx, journal.NewSources(tx), cfg.Worker.MaxAttempts))
		})
	}
}

func NewEntryStore(pool *pgxpool.Pool) *EntryStore {
	return &EntryStore{pool: pool}
}

func (s *EntryStore) WithinEntryCreation(ctx context.Context, run func(port.EntryWrites) error) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		cfg, err := config.LoadRuntime(ctx, tx)
		if err != nil {
			return err
		}
		return run(port.EntryWrites{
			Create:             journal.NewEntryWriter(tx),
			ScheduleExtraction: thinking.NewExtractionScheduler(tx, cfg.Worker.MaxAttempts),
		})
	})
}
