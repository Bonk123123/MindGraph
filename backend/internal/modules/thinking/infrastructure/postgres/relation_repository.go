package postgres

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/semantic/entity"
	platform "MindGraph/internal/platform/postgres"
)

type RelationRepository struct {
	db platform.DBTX
}

func NewRelationRepository(db platform.DBTX) *RelationRepository {
	return &RelationRepository{db: db}
}

func (r *RelationRepository) DeleteRelations(ctx context.Context, userID uuid.UUID, ids []uuid.UUID) error {
	const query = `DELETE FROM relations WHERE user_id = $1 AND id = ANY($2::uuid[])`
	_, err := r.db.Exec(ctx, query, userID, ids)
	return err
}

func (r *RelationRepository) DeleteGeneratedByThought(ctx context.Context, userID, thoughtID uuid.UUID) error {
	const query = `DELETE FROM relations WHERE user_id = $1 AND $2 IN (source_id, target_id) AND generated`
	_, err := r.db.Exec(ctx, query, userID, thoughtID)
	return err
}

func (r *RelationRepository) Insert(ctx context.Context, pair entity.Relation, generated bool) error {
	const query = `
		INSERT INTO relations (id, user_id, source_id, target_id, similarity, created_at, generated)
		VALUES ($1, $2, $3, $4, $5, $6, $7)
	`
	_, err := r.db.Exec(ctx, query, pair.ID, pair.UserID, pair.SourceID, pair.TargetID, pair.Similarity, pair.CreatedAt, generated)
	return err
}

func (r *RelationRepository) Pairs(ctx context.Context, userID uuid.UUID, ids []uuid.UUID, minSimilarity float64) ([]entity.Relation, error) {
	const query = `
		WITH owned AS MATERIALIZED (
			SELECT e.thought_id, e.model, e.embedding
			FROM thoughts t JOIN thought_embeddings e ON e.thought_id = t.id
			WHERE t.user_id = $1
		), candidates AS MATERIALIZED (
			SELECT LEAST(fresh.thought_id, other.thought_id) AS source_id,
				GREATEST(fresh.thought_id, other.thought_id) AS target_id,
				CASE WHEN vector_dims(fresh.embedding) = vector_dims(other.embedding)
					THEN 1 - (fresh.embedding <=> other.embedding) END AS similarity
			FROM owned fresh
			JOIN owned other ON other.model = fresh.model
			WHERE fresh.thought_id = ANY($2::uuid[])
				AND fresh.thought_id <> other.thought_id
				AND (fresh.thought_id < other.thought_id OR other.thought_id <> ALL($2::uuid[]))
		)
		SELECT id, source_id, target_id, similarity, created_at FROM relations WHERE user_id = $1
		UNION ALL
		SELECT $4::uuid, c.source_id, c.target_id, c.similarity, statement_timestamp()
		FROM candidates c
		WHERE c.similarity BETWEEN $3 AND 1
			AND NOT EXISTS (
				SELECT 1 FROM relations r
				WHERE r.user_id = $1 AND r.source_id = c.source_id AND r.target_id = c.target_id
			)
	`
	rows, err := r.db.Query(ctx, query, userID, ids, minSimilarity, uuid.Nil)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var pairs []entity.Relation
	for rows.Next() {
		pair := entity.Relation{UserID: userID}
		if err := rows.Scan(&pair.ID, &pair.SourceID, &pair.TargetID, &pair.Similarity, &pair.CreatedAt); err != nil {
			return nil, err
		}
		pairs = append(pairs, pair)
	}
	return pairs, rows.Err()
}
