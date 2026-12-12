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
	layout.place(nodes)
	previous, err := store.Snapshot(ctx, userID)
	if err != nil && !errors.Is(err, ErrSnapshotNotFound) {
		return Graph{}, fmt.Errorf("load graph positions: %w", err)
	}
	if err := applyPositions(nodes, previous.Nodes, updates); err != nil {
		return Graph{}, err
	}
	graph := Graph{Nodes: nodes, Edges: edges, Layout: layout}
	if err := store.Save(ctx, userID, graph); err != nil {
		return Graph{}, fmt.Errorf("save graph: %w", err)
	}
	return graph, nil
}
