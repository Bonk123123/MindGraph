package application

import (
	"errors"
	"math"

	"github.com/google/uuid"
)

var (
	ErrInvalidPositions = errors.New("invalid graph positions")
	ErrNodeNotFound     = errors.New("graph node not found")
)

type PositionUpdate struct {
	ID       uuid.UUID
	Position *Position
	Pinned   bool
}

func applyPositions(nodes, previous []GraphNode, updates []PositionUpdate) error {
	if len(updates) > 1000 {
		return ErrInvalidPositions
	}
	byID := make(map[uuid.UUID]PositionUpdate, len(updates))
	for _, update := range updates {
		_, duplicate := byID[update.ID]
		if update.ID == uuid.Nil || duplicate || (update.Pinned && update.Position == nil) {
			return ErrInvalidPositions
		}
		if pos := update.Position; pos != nil && (math.IsNaN(pos.X) || math.IsNaN(pos.Y) || math.IsInf(pos.X, 0) || math.IsInf(pos.Y, 0)) {
			return ErrInvalidPositions
		}
		byID[update.ID] = update
	}

	pins := make(map[uuid.UUID]Position)
	for _, node := range previous {
		if node.Pinned {
			pins[node.ID] = node.Position
		}
	}
	var matched int
	for i := range nodes {
		node := &nodes[i]
		if update, ok := byID[node.ID]; ok {
			matched++
			if update.Pinned {
				node.Position, node.Pinned = *update.Position, true
			}
		} else if position, ok := pins[node.ID]; ok {
			node.Position, node.Pinned = position, true
		}
	}
	if matched != len(updates) {
		return ErrNodeNotFound
	}
	return nil
}
