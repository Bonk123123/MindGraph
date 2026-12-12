package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/clustering/application"
	"MindGraph/internal/modules/clustering/domain/entity"
)

// Repository uses the caller's extraction transaction.
type Repository struct {
	tx pgx.Tx
}

func NewRepository(tx pgx.Tx) *Repository {
	return &Repository{tx: tx}
}

func (r *Repository) IsClustered(ctx context.Context, userID, thoughtID uuid.UUID) (bool, error) {
	const query = `SELECT EXISTS (SELECT 1 FROM cluster_memberships WHERE user_id = $1 AND thought_id = $2)`
	var clustered bool
	err := r.tx.QueryRow(ctx, query, userID, thoughtID).Scan(&clustered)
	return clustered, err
}

func (r *Repository) FindNearest(ctx context.Context, userID uuid.UUID, model string, vector []float32, minSimilarity float64) (*application.Match, error) {
	const query = `
		SELECT c.id, score.similarity
		FROM clusters c
		CROSS JOIN LATERAL (
			SELECT CASE WHEN vector_dims(c.centroid) = cardinality($3::real[])
				THEN 1 - (c.centroid <=> $3::real[]::vector) END AS similarity
		) score
		WHERE c.user_id = $1 AND c.model = $2 AND score.similarity BETWEEN $4 AND 1
		ORDER BY score.similarity DESC, c.id
		LIMIT 1
		FOR NO KEY UPDATE OF c
	`
	var match application.Match
	err := r.tx.QueryRow(ctx, query, userID, model, vector, minSimilarity).Scan(&match.ID, &match.Similarity)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &match, nil
}

func (r *Repository) Assign(ctx context.Context, userID, thoughtID uuid.UUID, match application.Match) error {
	const insert = `
		INSERT INTO cluster_memberships (user_id, cluster_id, thought_id, relevance)
		VALUES ($1, $2, $3, $4)
	`
	if _, err := r.tx.Exec(ctx, insert, userID, match.ID, thoughtID, match.Similarity); err != nil {
		return err
	}
	_, err := r.tx.Exec(ctx, "SELECT refresh_cluster_centroid($1)", match.ID)
	return err
}

func (r *Repository) Create(ctx context.Context, userID uuid.UUID, model string, result entity.Analysis, metrics application.Metrics) error {
	clusterID := uuid.New()
	const insertCluster = `
		INSERT INTO clusters (id, user_id, model, title, description, centroid)
		VALUES ($1, $2, $3, $4, $5, $6::real[]::vector)
	`
	if _, err := r.tx.Exec(ctx, insertCluster, clusterID, userID, model, result.Title, result.Description, metrics.Centroid); err != nil {
		return err
	}

	const insertMembers = `
		INSERT INTO cluster_memberships (user_id, cluster_id, thought_id, relevance)
		SELECT $1, $2, m.id, m.score
		FROM unnest($3::uuid[], $4::double precision[]) AS m(id, score)
	`
	_, err := r.tx.Exec(ctx, insertMembers, userID, clusterID, metrics.Thoughts, metrics.Relevance)
	return err
}
