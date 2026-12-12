package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/thinking/application/semantics"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

func (r *ThoughtRepository) Search(ctx context.Context, userID uuid.UUID, text string, embedding entity.Embedding, limit int) ([]semantics.SearchHit, error) {
	const query = `
		WITH candidates AS (
			SELECT t.*, strpos(lower(t.title), lower($2)) > 0 AS title_match,
				strpos(lower(t.content), lower($2)) > 0 AS content_match,
				CASE WHEN vector_dims(e.embedding) = cardinality($4::real[])
					THEN 1 - (e.embedding <=> $4::real[]::vector) END AS similarity
			FROM thoughts t
			LEFT JOIN thought_embeddings e ON e.thought_id = t.id AND e.model = $3
			WHERE t.user_id = $1
		)
		SELECT ` + thoughtColumns + `, similarity FROM candidates
		WHERE title_match OR content_match OR similarity >= 0.5
		ORDER BY title_match DESC, content_match DESC, similarity DESC NULLS LAST, created_at DESC, id
		LIMIT $5
	`
	rows, err := r.db.Query(ctx, query, userID, text, embedding.Model, embedding.Vector, limit)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (semantics.SearchHit, error) {
		var similarity *float64
		thought, err := scanThought(row, &similarity)
		return semantics.SearchHit{Thought: thought, Similarity: similarity}, err
	})
}
