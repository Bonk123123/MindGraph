package application

import "github.com/google/uuid"

// Graph is the assembled read model.
type Graph struct {
	Nodes  []GraphNode
	Edges  []GraphEdge
	Layout Layout
}

type NodeType string

const (
	NodeThought NodeType = "thought"
	NodeCluster NodeType = "cluster"
)

type Position struct {
	X float64
	Y float64
}

type GraphNode struct {
	ID           uuid.UUID
	Type         NodeType
	Title        string
	Content      string
	Importance   float64
	ClusterIDs   []uuid.UUID
	HasEmbedding bool
	Position     Position
	Pinned       bool
}

type Neighbor struct {
	SourceID   uuid.UUID
	TargetID   uuid.UUID
	Similarity float64
}

type GraphEdgeType string

const (
	EdgeRelation   GraphEdgeType = "relation"
	EdgeMembership GraphEdgeType = "membership"
)

type GraphEdge struct {
	ID       string
	SourceID uuid.UUID
	TargetID uuid.UUID
	Type     GraphEdgeType
	Weight   float64
}
