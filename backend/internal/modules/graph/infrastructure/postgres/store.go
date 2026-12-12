package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/graph/application"
	platform "MindGraph/internal/platform/postgres"
)

type Store struct {
	db platform.DBTX
}

func NewStore(db platform.DBTX) *Store {
	return &Store{db: db}
}

func (s *Store) Snapshot(ctx context.Context, userID uuid.UUID) (application.Graph, error) {
	// Older documents rebuild through the same locked path as a missing snapshot.
	const query = `SELECT graph FROM graph_snapshots WHERE user_id = $1 AND graph->'version' = to_jsonb($2::integer)`
	var doc snapshotDocument
	err := s.db.QueryRow(ctx, query, userID, snapshotVersion).Scan(&doc)
	if errors.Is(err, pgx.ErrNoRows) {
		return application.Graph{}, application.ErrSnapshotNotFound
	}
	return doc.graph(), err
}

func (s *Store) Save(ctx context.Context, userID uuid.UUID, graph application.Graph) error {
	const save = `
		INSERT INTO graph_snapshots (user_id, graph) VALUES ($1, $2::jsonb)
		ON CONFLICT (user_id) DO UPDATE SET graph = EXCLUDED.graph, updated_at = clock_timestamp()
	`
	_, err := s.db.Exec(ctx, save, userID, snapshotOf(graph))
	return err
}
