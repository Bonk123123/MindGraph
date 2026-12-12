package semantics

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/semantic"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type RelationStore interface {
	CreationFacts(context.Context, entity.Relation) (RelationFacts, error)
	InsertManual(context.Context, entity.Relation) error
	Get(ctx context.Context, userID, id uuid.UUID) (entity.Relation, error)
	Update(ctx context.Context, userID, id uuid.UUID, similarity float64) (entity.Relation, error)
	Delete(ctx context.Context, userID, id uuid.UUID) error
	ListByThought(ctx context.Context, userID, thoughtID uuid.UUID) ([]entity.Relation, error)
}

type RelationFacts struct {
	BothThoughtsExist bool
	Duplicate         bool
	SourceDegree      int
	TargetDegree      int
}

type RelationWrites struct {
	Store        RelationStore
	RefreshGraph func(context.Context, uuid.UUID) error
	Policy       entity.RelationPolicy
}

type RelationWriteScope func(context.Context, uuid.UUID, func(RelationWrites) error) error

type Relations struct {
	store  RelationStore
	within RelationWriteScope
}

func NewRelations(store RelationStore, within RelationWriteScope) *Relations {
	return &Relations{store: store, within: within}
}

func (s *Relations) write(ctx context.Context, userID uuid.UUID, run func(RelationWrites) error) error {
	return s.within(ctx, userID, func(writes RelationWrites) error {
		if err := run(writes); err != nil {
			return err
		}
		return writes.RefreshGraph(ctx, userID)
	})
}

func (s *Relations) Create(ctx context.Context, userID, sourceID, targetID uuid.UUID, similarity float64) (entity.Relation, error) {
	relation, err := entity.NewRelation(userID, sourceID, targetID, similarity)
	if err != nil {
		return entity.Relation{}, err
	}
	err = s.write(ctx, userID, func(writes RelationWrites) error {
		facts, err := writes.Store.CreationFacts(ctx, relation)
		if err != nil {
			return err
		}
		switch {
		case !facts.BothThoughtsExist:
			return domain.ErrNotFound
		case facts.Duplicate:
			return domain.ErrRelationExists
		case !writes.Policy.HasCapacity(facts.SourceDegree, facts.TargetDegree):
			return domain.ErrRelationLimit
		default:
			return writes.Store.InsertManual(ctx, relation)
		}
	})
	if err != nil {
		return entity.Relation{}, err
	}
	return relation, nil
}

func (s *Relations) Get(ctx context.Context, userID, id uuid.UUID) (entity.Relation, error) {
	return s.store.Get(ctx, userID, id)
}

func (s *Relations) Update(ctx context.Context, userID, id uuid.UUID, similarity float64) (entity.Relation, error) {
	if !entity.ValidSimilarity(similarity) {
		return entity.Relation{}, domain.ErrInvalidRelation
	}
	var updated entity.Relation
	err := s.write(ctx, userID, func(writes RelationWrites) error {
		var err error
		updated, err = writes.Store.Update(ctx, userID, id, similarity)
		return err
	})
	return updated, err
}

func (s *Relations) Delete(ctx context.Context, userID, id uuid.UUID) error {
	return s.write(ctx, userID, func(writes RelationWrites) error {
		return writes.Store.Delete(ctx, userID, id)
	})
}

func (s *Relations) ListByThought(ctx context.Context, userID, thoughtID uuid.UUID) ([]entity.Relation, error) {
	return s.store.ListByThought(ctx, userID, thoughtID)
}
