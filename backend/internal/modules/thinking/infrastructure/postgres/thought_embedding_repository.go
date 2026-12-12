package postgres

import (
	"context"
	"fmt"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/semantic/entity"
	platform "MindGraph/internal/platform/postgres"
)

type ThoughtEmbeddingRepository struct {
	db platform.DBTX
}

func NewThoughtEmbeddingRepository(db platform.DBTX) *ThoughtEmbeddingRepository {
	return &ThoughtEmbeddingRepository{db: db}
}

func (r *ThoughtEmbeddingRepository) SaveAll(ctx context.Context, embeddings []entity.ThoughtEmbedding) error {
	const query = `
		INSERT INTO thought_embeddings (thought_id, model, embedding, created_at)
		VALUES ($1, $2, $3::real[]::vector, $4)
	`
	for _, row := range embeddings {
		if _, err := r.db.Exec(ctx, query, row.ThoughtID, row.Embedding.Model, row.Embedding.Vector, row.CreatedAt); err != nil {
			return fmt.Errorf("save thought embedding for %s: %w", row.ThoughtID, err)
		}
	}
	return nil
}

func (r *ThoughtEmbeddingRepository) Delete(ctx context.Context, thoughtID uuid.UUID) error {
	_, err := r.db.Exec(ctx, "DELETE FROM thought_embeddings WHERE thought_id = $1", thoughtID)
	return err
}
