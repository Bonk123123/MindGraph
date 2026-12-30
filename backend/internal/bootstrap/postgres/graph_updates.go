package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/modules/graph"
	graphapp "MindGraph/internal/modules/graph/application"
	platform "MindGraph/internal/platform/postgres"
)

func refreshGraph(ctx context.Context, tx pgx.Tx, userID uuid.UUID) error {
	cfg, err := config.LoadRuntime(ctx, tx)
	if err != nil {
		return err
	}
	_, err = graphapp.Refresh(ctx, graphSources{db: tx}, graph.NewSnapshots(tx), userID, graphLayout(cfg.Graph))
	return err
}

func WithUserGraphLock(pool *pgxpool.Pool) func(context.Context, uuid.UUID, func(platform.DBTX) error) error {
	return func(ctx context.Context, userID uuid.UUID, run func(platform.DBTX) error) error {
		return withGraphLock(ctx, pool, userID, func(tx pgx.Tx) error { return run(tx) })
	}
}

type Graphs struct {
	pool *pgxpool.Pool
}

func NewGraphs(pool *pgxpool.Pool) *Graphs { return &Graphs{pool: pool} }

func (s *Graphs) UpdatePositions(ctx context.Context, userID uuid.UUID, updates []graphapp.PositionUpdate) (graphapp.Graph, error) {
	var snapshot graphapp.Graph
	err := withGraphLock(ctx, s.pool, userID, func(tx pgx.Tx) error {
		cfg, err := config.LoadRuntime(ctx, tx)
		if err != nil {
			return err
		}
		snapshot, err = graphapp.UpdatePositions(ctx, graphSources{db: tx}, graph.NewSnapshots(tx), userID, graphLayout(cfg.Graph), updates)
		return err
	})
	return snapshot, err
}

func (s *Graphs) Get(ctx context.Context, userID uuid.UUID) (graphapp.Graph, error) {
	cfg, err := config.LoadRuntime(ctx, s.pool)
	if err != nil {
		return graphapp.Graph{}, err
	}
	snapshot, err := graph.NewSnapshots(s.pool).Snapshot(ctx, userID)
	if !needsLayout(snapshot, err, graphLayout(cfg.Graph)) {
		return snapshot, err
	}

	err = withGraphLock(ctx, s.pool, userID, func(tx pgx.Tx) error {
		cfg, err := config.LoadRuntime(ctx, tx)
		if err != nil {
			return err
		}
		layout := graphLayout(cfg.Graph)
		store := graph.NewSnapshots(tx)
		snapshot, err = store.Snapshot(ctx, userID)
		if needsLayout(snapshot, err, layout) {
			snapshot, err = graphapp.Refresh(ctx, graphSources{db: tx}, store, userID, layout)
		}
		return err
	})
	return snapshot, err
}

func needsLayout(snapshot graphapp.Graph, err error, layout graphapp.Layout) bool {
	return errors.Is(err, graphapp.ErrSnapshotNotFound) || (err == nil && snapshot.Layout != layout)
}

func graphLayout(cfg config.Graph) graphapp.Layout {
	return graphapp.Layout{
		Version:     graphapp.SemanticLayoutVersion,
		NodeSpacing: cfg.NodeSpacing, GroupGap: *cfg.GroupGap, RowWidth: cfg.RowWidth, PositionJitter: cfg.PositionJitter,
	}
}

// Take the per-user lock before touching any source rows or rebuilding the snapshot.
func withGraphLock(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, run func(pgx.Tx) error) error {
	return pgx.BeginTxFunc(ctx, pool, pgx.TxOptions{IsoLevel: pgx.ReadCommitted}, func(tx pgx.Tx) error {
		const lock = `SELECT pg_advisory_xact_lock(hashtextextended('graph.snapshot:' || $1::text, 0))`
		if _, err := tx.Exec(ctx, lock, userID.String()); err != nil {
			return err
		}
		return run(tx)
	})
}
