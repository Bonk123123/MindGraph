package application

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
)

var ErrSnapshotNotFound = errors.New("graph snapshot not found")

type Snapshots interface {
	Snapshot(context.Context, uuid.UUID) (Graph, error)
}

type Sources interface {
	Nodes(context.Context, uuid.UUID) ([]GraphNode, error)
	Edges(context.Context, uuid.UUID) ([]GraphEdge, error)
	Neighbors(context.Context, uuid.UUID, []uuid.UUID) ([]Neighbor, error)
}

type SnapshotStore interface {
	Snapshots
	Save(context.Context, uuid.UUID, Graph) error
}

// Refresh rebuilds the read model within the caller's transaction.
func Refresh(ctx context.Context, sources Sources, store SnapshotStore, userID uuid.UUID, layout Layout) (Graph, error) {
	return UpdatePositions(ctx, sources, store, userID, layout, nil)
}

func UpdatePositions(ctx context.Context, sources Sources, store SnapshotStore, userID uuid.UUID, layout Layout, updates []PositionUpdate) (Graph, error) {
	nodes, err := sources.Nodes(ctx, userID)
	if err != nil {
		return Graph{}, fmt.Errorf("load graph nodes: %w", err)
	}
	edges, err := sources.Edges(ctx, userID)
	if err != nil {
		return Graph{}, fmt.Errorf("load graph edges: %w", err)
	}
	previous, err := store.Snapshot(ctx, userID)
	if err != nil && !errors.Is(err, ErrSnapshotNotFound) {
		return Graph{}, fmt.Errorf("load graph positions: %w", err)
	}
	if err := applyPositions(nodes, previous.Nodes, updates); err != nil {
		return Graph{}, err
	}
	graph := Graph{Nodes: nodes, Edges: edges, Layout: layout}
	placed, pending := graph.placements(previous)
	var ids []uuid.UUID
	for _, node := range pending {
		if node.HasEmbedding {
			ids = append(ids, node.ID)
		}
	}
	var neighbors []Neighbor
	if len(ids) > 0 {
		neighbors, err = sources.Neighbors(ctx, userID, ids)
		if err != nil {
			return Graph{}, fmt.Errorf("load graph neighbors: %w", err)
		}
	}
	neighbors = append(neighbors, textNeighbors(nodes, pending)...)
	layout.place(placed, pending, edges, neighbors)
	if err := store.Save(ctx, userID, graph); err != nil {
		return Graph{}, fmt.Errorf("save graph: %w", err)
	}
	return graph, nil
}
