package semantics

import (
	"context"
	"fmt"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type RelationCandidates interface {
	Pairs(context.Context, uuid.UUID, []uuid.UUID, float64) ([]entity.Relation, error)
	DeleteRelations(context.Context, uuid.UUID, []uuid.UUID) error
	Insert(context.Context, entity.Relation, bool) error
}

// RelateEmbeddings uses the transaction that stored the new embeddings.
func RelateEmbeddings(ctx context.Context, repo RelationCandidates, userID uuid.UUID, ids []uuid.UUID, policy entity.RelationPolicy) error {
	if len(ids) == 0 {
		return nil
	}
	pairs, err := repo.Pairs(ctx, userID, ids, policy.MinSimilarity)
	if err != nil {
		return fmt.Errorf("find similar thoughts: %w", err)
	}
	add, remove := policy.Select(pairs)
	if len(remove) > 0 {
		if err := repo.DeleteRelations(ctx, userID, remove); err != nil {
			return fmt.Errorf("delete weaker relations: %w", err)
		}
	}
	for _, relation := range add {
		if err := repo.Insert(ctx, relation, true); err != nil {
			return fmt.Errorf("save thought relation: %w", err)
		}
	}
	return nil
}
