package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/modules/clustering"
	clusterapp "MindGraph/internal/modules/clustering/application"
	"MindGraph/internal/modules/journal"
	"MindGraph/internal/modules/journal/application/contract"
	"MindGraph/internal/modules/thinking"
	"MindGraph/internal/modules/thinking/application/port"
	processingpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
)

type ExtractionTransactions struct {
	pool *pgxpool.Pool
	cfg  *config.Runtime
}

func NewExtractionTransactions(pool *pgxpool.Pool) *ExtractionTransactions {
	return &ExtractionTransactions{pool: pool}
}

func (u *ExtractionTransactions) WithConfig(cfg config.Runtime) *ExtractionTransactions {
	return &ExtractionTransactions{pool: u.pool, cfg: &cfg}
}

func (u *ExtractionTransactions) WithinExtraction(ctx context.Context, userID uuid.UUID, run func(port.ExtractionWrites) error) error {
	return withGraphLock(ctx, u.pool, userID, func(tx pgx.Tx) error {
		cfg := u.cfg
		if cfg == nil {
			loaded, err := config.LoadRuntime(ctx, tx)
			if err != nil {
				return err
			}
			cfg = &loaded
		}
		entries := journal.NewSources(tx)
		lockEntry := func(ctx context.Context, userID, entryID uuid.UUID) (int, error) {
			version, err := entries.LockForExtraction(ctx, userID, entryID)
			if errors.Is(err, contract.ErrSourceNotFound) {
				return 0, port.ErrOutdatedEntry
			}
			return version, err
		}
		assignment := clustering.NewAssignment(tx, clusterCandidates{tx: tx}, clusterapp.AssignmentSettings{
			MinClusterSimilarity:   *cfg.Clustering.MinClusterSimilarity,
			MinCandidateSimilarity: *cfg.Clustering.MinCandidateSimilarity,
			MinThoughts:            cfg.Clustering.MinThoughts,
		})
		writes := thinking.NewExtractionWrites(tx, lockEntry, assignment.Execute, func(ctx context.Context, userID uuid.UUID) error {
			// A layout can change while a job is analyzing text.
			return refreshGraph(ctx, tx, userID)
		})
		writes.RelationPolicy = relationPolicy(cfg.Relations)
		return run(writes)
	})
}

func (u *ExtractionTransactions) Cancel(ctx context.Context, id, token uuid.UUID) error {
	return processingpostgres.NewJobRepository(u.pool).Cancel(ctx, id, token)
}
