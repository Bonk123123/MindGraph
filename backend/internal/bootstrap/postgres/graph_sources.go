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
		SELECT id, type, title, content, importance, cluster_ids
		FROM (
			SELECT t.id, 'thought' AS type, t.title, t.content, t.importance, t.created_at,
				CASE WHEN m.cluster_id IS NULL THEN ARRAY[]::uuid[] ELSE ARRAY[m.cluster_id] END AS cluster_ids
			FROM thoughts t
			LEFT JOIN cluster_memberships m ON m.user_id = t.user_id AND m.thought_id = t.id
			WHERE t.user_id = $1
			UNION ALL
			SELECT id, 'cluster', title, description, importance, created_at, ARRAY[]::uuid[]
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
		err := row.Scan(&node.ID, &node.Type, &node.Title, &node.Content, &node.Importance, &node.ClusterIDs)
		return node, err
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
