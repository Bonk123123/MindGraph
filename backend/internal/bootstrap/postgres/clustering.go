package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/modules/clustering"
	"MindGraph/internal/modules/clustering/application"
)

func ClusterWrites(pool *pgxpool.Pool) application.WriteScope {
	return func(ctx context.Context, userID uuid.UUID, run func(application.Writes) error) error {
		return withGraphLock(ctx, pool, userID, func(tx pgx.Tx) error {
			return run(clustering.NewWrites(tx,
				func(ctx context.Context, userID uuid.UUID) error { return refreshGraph(ctx, tx, userID) }))
		})
	}
}
