package entity

import (
	"testing"

	"github.com/google/uuid"
)

func TestSelectRelationsKeepsStrongerPairsWithinBothLimits(t *testing.T) {
	left, right, weakest := uuid.New(), uuid.New(), uuid.New()
	var pairs []Relation
	for range MaxRelationsPerThought - 1 {
		pairs = append(pairs, Relation{ID: uuid.New(), SourceID: left, TargetID: uuid.New(), Similarity: 0.95})
		pairs = append(pairs, Relation{ID: uuid.New(), SourceID: uuid.New(), TargetID: right, Similarity: 0.95})
	}
	pairs = append(pairs,
		Relation{ID: weakest, SourceID: uuid.New(), TargetID: right, Similarity: 0.80},
		Relation{SourceID: left, TargetID: right, Similarity: 0.90},
		Relation{SourceID: left, TargetID: uuid.New(), Similarity: 0.85},
		Relation{SourceID: uuid.New(), TargetID: right, Similarity: 0.85},
	)
	add, remove := DefaultRelationPolicy().Select(pairs)
	if len(add) != 1 || add[0].SourceID != left || add[0].TargetID != right || add[0].ID == uuid.Nil {
		t.Fatalf("unexpected added pairs: %+v", add)
	}
	if len(remove) != 1 || remove[0] != weakest {
		t.Fatalf("unexpected removed pairs: %v", remove)
	}
}
