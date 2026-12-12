package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/modules/journal"
	"MindGraph/internal/modules/thinking"
	semantics "MindGraph/internal/modules/thinking/application/semantics"
	thoughts "MindGraph/internal/modules/thinking/application/thoughts"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

func ThoughtWrites(pool *pgxpool.Pool) thoughts.WriteScope {
	return func(ctx context.Context, userID uuid.UUID, run func(thoughts.Writes) error) error {
		return withGraphLock(ctx, pool, userID, func(tx pgx.Tx) error {
			writes := thinking.NewThoughtWrites(tx, journal.NewSources(tx).LockMatchingVersion,
				func(ctx context.Context, userID uuid.UUID) error { return refreshGraph(ctx, tx, userID) })
			return run(writes)
		})
	}
}

func RelationWrites(pool *pgxpool.Pool) semantics.RelationWriteScope {
	return func(ctx context.Context, userID uuid.UUID, run func(semantics.RelationWrites) error) error {
		return withGraphLock(ctx, pool, userID, func(tx pgx.Tx) error {
			cfg, err := config.LoadRuntime(ctx, tx)
			if err != nil {
				return err
			}
			writes := thinking.NewRelationWrites(tx,
				func(ctx context.Context, userID uuid.UUID) error { return refreshGraph(ctx, tx, userID) })
			writes.Policy = relationPolicy(cfg.Relations)
			return run(writes)
		})
	}
}

func relationPolicy(cfg config.Relations) entity.RelationPolicy {
	return entity.RelationPolicy{MinSimilarity: *cfg.MinSimilarity, MaxPerThought: cfg.MaxPerThought}
}
