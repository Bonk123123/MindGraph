package postgres

import (
	"github.com/google/uuid"

	"MindGraph/internal/modules/graph/application"
)

const snapshotVersion = 2

type snapshotDocument struct {
	Version int                `json:"version"`
	Layout  application.Layout `json:"layout"`
	Nodes   []snapshotNode     `json:"nodes"`
	Edges   []snapshotEdge     `json:"edges"`
}

type snapshotNode struct {
	ID         uuid.UUID            `json:"id"`
	Type       application.NodeType `json:"type"`
	Title      string               `json:"title"`
	Content    string               `json:"content"`
	Importance float64              `json:"importance"`
	ClusterIDs []uuid.UUID          `json:"cluster_ids"`
	Position   snapshotPosition     `json:"position"`
	Pinned     bool                 `json:"pinned"`
}

type snapshotPosition struct {
	X float64 `json:"x"`
	Y float64 `json:"y"`
}

type snapshotEdge struct {
	ID       string                    `json:"id"`
	SourceID uuid.UUID                 `json:"source_id"`
	TargetID uuid.UUID                 `json:"target_id"`
	Type     application.GraphEdgeType `json:"type"`
	Weight   float64                   `json:"weight"`
}

func snapshotOf(graph application.Graph) snapshotDocument {
	out := snapshotDocument{Version: snapshotVersion, Layout: graph.Layout}
	if graph.Nodes != nil {
		out.Nodes = make([]snapshotNode, len(graph.Nodes))
		for i, n := range graph.Nodes {
			out.Nodes[i] = snapshotNode{
				ID: n.ID, Type: n.Type, Title: n.Title, Content: n.Content, Importance: n.Importance,
				ClusterIDs: n.ClusterIDs, Position: snapshotPosition(n.Position), Pinned: n.Pinned,
			}
		}
	}
	if graph.Edges != nil {
		out.Edges = make([]snapshotEdge, len(graph.Edges))
		for i, e := range graph.Edges {
			out.Edges[i] = snapshotEdge(e)
		}
	}
	return out
}

func (doc snapshotDocument) graph() application.Graph {
	graph := application.Graph{Layout: doc.Layout}
	if doc.Nodes != nil {
		graph.Nodes = make([]application.GraphNode, len(doc.Nodes))
		for i, n := range doc.Nodes {
			graph.Nodes[i] = application.GraphNode{
				ID: n.ID, Type: n.Type, Title: n.Title, Content: n.Content, Importance: n.Importance,
				ClusterIDs: n.ClusterIDs, Position: application.Position(n.Position), Pinned: n.Pinned,
			}
		}
	}
	if doc.Edges != nil {
		graph.Edges = make([]application.GraphEdge, len(doc.Edges))
		for i, e := range doc.Edges {
			graph.Edges[i] = application.GraphEdge(e)
		}
	}
	return graph
}
