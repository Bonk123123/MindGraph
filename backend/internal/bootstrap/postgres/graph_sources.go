package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/graph/application"
	platform "MindGraph/internal/platform/postgres"
)

type graphSources struct {
	db platform.DBTX
}

func (s graphSources) Nodes(ctx context.Context, userID uuid.UUID) ([]application.GraphNode, error) {
	const query = `
		SELECT id, type, title, content, importance, cluster_ids, has_embedding
		FROM (
			SELECT t.id, 'thought' AS type, t.title, t.content, t.importance, t.created_at,
				CASE WHEN m.cluster_id IS NULL THEN ARRAY[]::uuid[] ELSE ARRAY[m.cluster_id] END AS cluster_ids,
				e.thought_id IS NOT NULL AS has_embedding
			FROM thoughts t
			LEFT JOIN thought_embeddings e ON e.thought_id = t.id
			LEFT JOIN cluster_memberships m ON m.user_id = t.user_id AND m.thought_id = t.id
			WHERE t.user_id = $1
			UNION ALL
			SELECT id, 'cluster', title, description, importance, created_at, ARRAY[]::uuid[], false
			FROM clusters WHERE user_id = $1
		) nodes
		ORDER BY created_at, id, type
	`
	rows, err := s.db.Query(ctx, query, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (application.GraphNode, error) {
		var node application.GraphNode
		err := row.Scan(&node.ID, &node.Type, &node.Title, &node.Content, &node.Importance, &node.ClusterIDs, &node.HasEmbedding)
		return node, err
	})
}

// Only compare thoughts that need a position against the user's existing vectors.
// These neighbors are layout inputs and do not create relations.
func (s graphSources) Neighbors(ctx context.Context, userID uuid.UUID, ids []uuid.UUID) ([]application.Neighbor, error) {
	const query = `
		WITH owned AS MATERIALIZED (
			SELECT e.thought_id, e.model, e.embedding
			FROM thought_embeddings e JOIN thoughts t ON t.id = e.thought_id
			WHERE t.user_id = $1
		)
		SELECT fresh.thought_id, nearby.thought_id, nearby.similarity
		FROM owned fresh
		CROSS JOIN LATERAL (
			SELECT other.thought_id,
				CASE WHEN vector_dims(fresh.embedding) = vector_dims(other.embedding)
					THEN 1 - (fresh.embedding <=> other.embedding) END AS similarity
			FROM owned other
			WHERE other.thought_id <> fresh.thought_id AND other.model = fresh.model
			ORDER BY similarity DESC NULLS LAST, other.thought_id
			LIMIT 6
		) nearby
		WHERE fresh.thought_id = ANY($2::uuid[]) AND nearby.similarity BETWEEN 0 AND 1
		ORDER BY fresh.thought_id, nearby.similarity DESC, nearby.thought_id
	`
	rows, err := s.db.Query(ctx, query, userID, ids)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (application.Neighbor, error) {
		var n application.Neighbor
		err := row.Scan(&n.SourceID, &n.TargetID, &n.Similarity)
		return n, err
	})
}

func (s graphSources) Edges(ctx context.Context, userID uuid.UUID) ([]application.GraphEdge, error) {
	const query = `
		SELECT id::text AS edge_id, source_id, target_id, 'relation' AS type, similarity
		FROM relations WHERE user_id = $1
		UNION ALL
		SELECT 'membership:' || cluster_id::text || ':' || thought_id::text,
			thought_id, cluster_id, 'membership', relevance
		FROM cluster_memberships WHERE user_id = $1
		ORDER BY type, edge_id
	`
	rows, err := s.db.Query(ctx, query, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (application.GraphEdge, error) {
		var edge application.GraphEdge
		err := row.Scan(&edge.ID, &edge.SourceID, &edge.TargetID, &edge.Type, &edge.Weight)
		return edge, err
	})
}
