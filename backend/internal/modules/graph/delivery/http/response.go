package http

import (
	"github.com/google/uuid"

	"MindGraph/internal/modules/graph/application"
)

type Response struct {
	Nodes []NodeResponse `json:"nodes"`
	Edges []EdgeResponse `json:"edges"`
}

type NodeResponse struct {
	ID         uuid.UUID            `json:"id"`
	Type       application.NodeType `json:"type"`
	Title      string               `json:"title"`
	Content    string               `json:"content"`
	Importance float64              `json:"importance"`
	ClusterIDs []uuid.UUID          `json:"cluster_ids"`
	Position   PositionResponse     `json:"position"`
	Pinned     bool                 `json:"pinned"`
}

type PositionResponse struct {
	X float64 `json:"x"`
	Y float64 `json:"y"`
}

type EdgeResponse struct {
	ID       string                    `json:"id"`
	SourceID uuid.UUID                 `json:"source_id"`
	TargetID uuid.UUID                 `json:"target_id"`
	Type     application.GraphEdgeType `json:"type"`
	Weight   float64                   `json:"weight"`
}

func responseOf(graph application.Graph) Response {
	var out Response
	if graph.Nodes != nil {
		out.Nodes = make([]NodeResponse, len(graph.Nodes))
		for i, n := range graph.Nodes {
			out.Nodes[i] = NodeResponse{
				ID: n.ID, Type: n.Type, Title: n.Title, Content: n.Content, Importance: n.Importance,
				ClusterIDs: n.ClusterIDs, Position: PositionResponse(n.Position), Pinned: n.Pinned,
			}
		}
	}
	if graph.Edges != nil {
		out.Edges = make([]EdgeResponse, len(graph.Edges))
		for i, e := range graph.Edges {
			out.Edges[i] = EdgeResponse(e)
		}
	}
	return out
}
