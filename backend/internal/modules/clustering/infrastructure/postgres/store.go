package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/clustering/application"
	"MindGraph/internal/modules/clustering/domain"
	"MindGraph/internal/modules/clustering/domain/entity"
	platform "MindGraph/internal/platform/postgres"
)

type Store struct {
	db platform.DBTX
}

func NewStore(db platform.DBTX) *Store {
	return &Store{db: db}
}

const clusterColumns = "id, user_id, title, description, centroid::real[], importance, created_at, updated_at"

func scanCluster(row pgx.Row) (entity.Cluster, error) {
	var c entity.Cluster
	err := row.Scan(&c.ID, &c.UserID, &c.Title, &c.Description, &c.Centroid, &c.Importance, &c.CreatedAt, &c.UpdatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		err = domain.ErrNotFound
	}
	return c, err
}

func (s *Store) List(ctx context.Context, userID uuid.UUID) ([]entity.Cluster, error) {
	const query = `SELECT ` + clusterColumns + ` FROM clusters WHERE user_id = $1 ORDER BY created_at DESC, id`
	rows, err := s.db.Query(ctx, query, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (entity.Cluster, error) {
		return scanCluster(row)
	})
}

func (s *Store) Get(ctx context.Context, userID, id uuid.UUID) (entity.Cluster, error) {
	const query = `SELECT ` + clusterColumns + ` FROM clusters WHERE user_id = $1 AND id = $2`
	return scanCluster(s.db.QueryRow(ctx, query, userID, id))
}

func (s *Store) Update(ctx context.Context, userID, id uuid.UUID, changes entity.Changes) (entity.Cluster, error) {
	const query = `
		UPDATE clusters
		SET title = COALESCE($3, title), description = COALESCE($4, description),
			importance = COALESCE($5, importance), updated_at = clock_timestamp()
		WHERE user_id = $1 AND id = $2
		RETURNING ` + clusterColumns
	return scanCluster(s.db.QueryRow(ctx, query, userID, id, changes.Title, changes.Description, changes.Importance))
}

func (s *Store) Delete(ctx context.Context, userID, id uuid.UUID) error {
	tag, err := s.db.Exec(ctx, "DELETE FROM clusters WHERE user_id = $1 AND id = $2", userID, id)
	if err == nil && tag.RowsAffected() == 0 {
		return domain.ErrNotFound
	}
	return err
}

func (s *Store) ListMembers(ctx context.Context, userID, id uuid.UUID) ([]application.Member, error) {
	const query = `
		SELECT m.cluster_id, m.thought_id, m.relevance, m.created_at, t.entry_id, t.title, t.content, t.type
		FROM cluster_memberships m
		JOIN thoughts t ON (t.user_id, t.id) = (m.user_id, m.thought_id)
		WHERE m.user_id = $1 AND m.cluster_id = $2
		ORDER BY m.relevance DESC, m.thought_id
	`
	rows, err := s.db.Query(ctx, query, userID, id)
	if err != nil {
		return nil, err
	}
	members, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (application.Member, error) {
		var m application.Member
		err := row.Scan(&m.ClusterID, &m.ThoughtID, &m.Relevance, &m.CreatedAt, &m.EntryID, &m.Title, &m.Content, &m.Type)
		return m, err
	})
	if err != nil || len(members) > 0 {
		return members, err
	}
	var exists bool
	const owned = `SELECT EXISTS (SELECT 1 FROM clusters WHERE user_id = $1 AND id = $2)`
	if err := s.db.QueryRow(ctx, owned, userID, id).Scan(&exists); err != nil {
		return nil, err
	}
	if !exists {
		return nil, domain.ErrNotFound
	}
	return members, nil
}

func (s *Store) RemoveMember(ctx context.Context, userID, id, thoughtID uuid.UUID) error {
	// Match the cluster lock order used when assigning a thought. The deletion trigger refreshes the centroid.
	const query = `
		WITH owned AS MATERIALIZED (
			SELECT id FROM clusters WHERE user_id = $1 AND id = $2 FOR NO KEY UPDATE
		)
		DELETE FROM cluster_memberships m USING owned
		WHERE m.user_id = $1 AND m.cluster_id = owned.id AND m.thought_id = $3
	`
	tag, err := s.db.Exec(ctx, query, userID, id, thoughtID)
	if err == nil && tag.RowsAffected() == 0 {
		return domain.ErrNotFound
	}
	return err
}
