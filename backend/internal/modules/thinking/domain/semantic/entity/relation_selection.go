package entity

import (
	"bytes"
	"cmp"
	"slices"

	"github.com/google/uuid"
)

const (
	MinRelationSimilarity  = 0.75
	MaxRelationsPerThought = 12
)

type RelationPolicy struct {
	MinSimilarity float64
	MaxPerThought int
}

func DefaultRelationPolicy() RelationPolicy {
	return RelationPolicy{MinSimilarity: MinRelationSimilarity, MaxPerThought: MaxRelationsPerThought}
}

func (p RelationPolicy) HasCapacity(sourceDegree, targetDegree int) bool {
	return sourceDegree < p.MaxPerThought && targetDegree < p.MaxPerThought
}

// Select takes the strongest pairs first while counting both endpoints
// against the degree limit. Candidates awaiting insertion have a nil ID.
func (p RelationPolicy) Select(pairs []Relation) (add []Relation, remove []uuid.UUID) {
	slices.SortFunc(pairs, func(a, b Relation) int {
		if order := cmp.Compare(b.Similarity, a.Similarity); order != 0 {
			return order
		}
		if a.ID == uuid.Nil && b.ID != uuid.Nil {
			return 1
		}
		if a.ID != uuid.Nil && b.ID == uuid.Nil {
			return -1
		}
		if order := bytes.Compare(a.SourceID[:], b.SourceID[:]); order != 0 {
			return order
		}
		return bytes.Compare(a.TargetID[:], b.TargetID[:])
	})
	degrees := make(map[uuid.UUID]int)
	for _, pair := range pairs {
		if !p.HasCapacity(degrees[pair.SourceID], degrees[pair.TargetID]) {
			if pair.ID != uuid.Nil {
				remove = append(remove, pair.ID)
			}
			continue
		}
		degrees[pair.SourceID]++
		degrees[pair.TargetID]++
		if pair.ID == uuid.Nil {
			pair.ID = uuid.New()
			add = append(add, pair)
		}
	}
	return add, remove
}
