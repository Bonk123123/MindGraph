package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	semantics "MindGraph/internal/modules/thinking/application/semantics"
	"MindGraph/internal/modules/thinking/domain/semantic"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
	platform "MindGraph/internal/platform/postgres"
)

type RelationStore struct {
	db platform.DBTX
}

func NewRelationStore(db platform.DBTX) *RelationStore {
	return &RelationStore{db: db}
}

func (s *RelationStore) CreationFacts(ctx context.Context, relation entity.Relation) (semantics.RelationFacts, error) {
	args := []any{relation.UserID, relation.SourceID, relation.TargetID}
	const owned = `SELECT count(*) FROM thoughts WHERE user_id = $1 AND id IN ($2, $3)`
	var count int
	if err := s.db.QueryRow(ctx, owned, args...).Scan(&count); err != nil {
		return semantics.RelationFacts{}, err
	}
	if count != 2 {
		return semantics.RelationFacts{}, nil
	}
	const degrees = `
			SELECT count(*) FILTER (WHERE $2 IN (source_id, target_id)),
			       count(*) FILTER (WHERE $3 IN (source_id, target_id)),
			       COALESCE(bool_or(source_id = $2 AND target_id = $3), false)
			FROM relations
			WHERE user_id = $1 AND (source_id IN ($2, $3) OR target_id IN ($2, $3))
		`
	facts := semantics.RelationFacts{BothThoughtsExist: true}
	err := s.db.QueryRow(ctx, degrees, args...).Scan(&facts.SourceDegree, &facts.TargetDegree, &facts.Duplicate)
	return facts, err
}

func (s *RelationStore) InsertManual(ctx context.Context, relation entity.Relation) error {
	err := NewRelationRepository(s.db).Insert(ctx, relation, false)
	var pgError *pgconn.PgError
	if errors.As(err, &pgError) && pgError.Code == "23503" {
		return domain.ErrNotFound
	}
	return err
}

const relationColumns = "id, user_id, source_id, target_id, similarity, created_at"

func scanRelation(row pgx.Row) (entity.Relation, error) {
	var r entity.Relation
	err := row.Scan(&r.ID, &r.UserID, &r.SourceID, &r.TargetID, &r.Similarity, &r.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		err = domain.ErrNotFound
	}
	return r, err
}

func (s *RelationStore) Get(ctx context.Context, userID, id uuid.UUID) (entity.Relation, error) {
	const query = `SELECT ` + relationColumns + ` FROM relations WHERE user_id = $1 AND id = $2`
	return scanRelation(s.db.QueryRow(ctx, query, userID, id))
}

func (s *RelationStore) Update(ctx context.Context, userID, id uuid.UUID, similarity float64) (entity.Relation, error) {
	const query = `UPDATE relations SET similarity = $3, generated = false WHERE user_id = $1 AND id = $2 RETURNING ` + relationColumns
	return scanRelation(s.db.QueryRow(ctx, query, userID, id, similarity))
}

func (s *RelationStore) Delete(ctx context.Context, userID, id uuid.UUID) error {
	result, err := s.db.Exec(ctx, "DELETE FROM relations WHERE user_id = $1 AND id = $2", userID, id)
	if err == nil && result.RowsAffected() == 0 {
		return domain.ErrNotFound
	}
	return err
}

func (s *RelationStore) ListByThought(ctx context.Context, userID, thoughtID uuid.UUID) ([]entity.Relation, error) {
	const ownsThought = `SELECT EXISTS (SELECT 1 FROM thoughts WHERE user_id = $1 AND id = $2)`
	var exists bool
	if err := s.db.QueryRow(ctx, ownsThought, userID, thoughtID).Scan(&exists); err != nil {
		return nil, err
	}
	if !exists {
		return nil, domain.ErrNotFound
	}
	const query = `SELECT ` + relationColumns + ` FROM relations
		WHERE user_id = $1 AND $2 IN (source_id, target_id) ORDER BY similarity DESC, id`
	rows, err := s.db.Query(ctx, query, userID, thoughtID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (entity.Relation, error) {
		return scanRelation(row)
	})
}
