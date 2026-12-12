package postgres

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/clustering/application"
	"MindGraph/internal/modules/clustering/application/contract"
)

// clusterCandidates reads the Thinking vectors and Clustering membership in
// the same transaction that will apply the assignment.
type clusterCandidates struct {
	tx pgx.Tx
}

func (r clusterCandidates) FindUnclusteredSimilar(ctx context.Context, input contract.Assignment, minSimilarity float64) ([]contract.Candidate, error) {
	const query = `
		SELECT t.id, t.title, t.content
		FROM thoughts t
		JOIN thought_embeddings e ON e.thought_id = t.id
		CROSS JOIN LATERAL (
			SELECT CASE WHEN vector_dims(e.embedding) = cardinality($4::real[])
				THEN 1 - (e.embedding <=> $4::real[]::vector) END AS similarity
		) score
		WHERE t.user_id = $1 AND t.id <> $2 AND e.model = $3
			AND score.similarity BETWEEN $5 AND 1
			AND NOT EXISTS (SELECT 1 FROM cluster_memberships m WHERE m.thought_id = t.id)
		ORDER BY score.similarity DESC, t.id
		FOR KEY SHARE OF t
	`
	rows, err := r.tx.Query(ctx, query, input.UserID, input.Thought.ID, input.Model, input.Embedding, minSimilarity)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (contract.Candidate, error) {
		var candidate contract.Candidate
		err := row.Scan(&candidate.ID, &candidate.Title, &candidate.Content)
		return candidate, err
	})
}

func (r clusterCandidates) MeasureCluster(ctx context.Context, userID uuid.UUID, ids []uuid.UUID) (application.Metrics, error) {
	const query = `
		WITH members AS MATERIALIZED (
			SELECT e.thought_id, e.embedding
			FROM thought_embeddings e
			JOIN thoughts t ON t.id = e.thought_id
			WHERE t.user_id = $1 AND e.thought_id = ANY($2::uuid[])
		), center AS (
			SELECT avg(embedding) AS centroid FROM members
		)
		SELECT center.centroid::real[], distances.ids, distances.relevance
		FROM center
		CROSS JOIN LATERAL (
			SELECT array_agg(m.thought_id ORDER BY m.thought_id) AS ids,
				array_agg(CASE WHEN score.value BETWEEN -1 AND 1 THEN score.value ELSE 0 END
					ORDER BY m.thought_id) AS relevance
			FROM members m
			CROSS JOIN LATERAL (SELECT 1 - (center.centroid <=> m.embedding) AS value) score
		) distances
	`
	var metrics application.Metrics
	if err := r.tx.QueryRow(ctx, query, userID, ids).Scan(&metrics.Centroid, &metrics.Thoughts, &metrics.Relevance); err != nil {
		return application.Metrics{}, err
	}
	if len(metrics.Thoughts) != len(ids) {
		return application.Metrics{}, fmt.Errorf("measured %d of %d cluster members", len(metrics.Thoughts), len(ids))
	}
	return metrics, nil
}
