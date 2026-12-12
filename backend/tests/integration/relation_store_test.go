package integration

import (
	"cmp"
	"context"
	"slices"

	"github.com/google/uuid"

	semantics "MindGraph/internal/modules/thinking/application/semantics"
	"MindGraph/internal/modules/thinking/domain/semantic"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type relationStore struct {
	thoughts *journalStore
	rows     map[uuid.UUID]entity.Relation
}

func (s *relationStore) WithinWrite(_ context.Context, _ uuid.UUID, run func(semantics.RelationWrites) error) error {
	return run(semantics.RelationWrites{Store: s, RefreshGraph: ignoreMutation, Policy: entity.DefaultRelationPolicy()})
}

func (s *relationStore) CreationFacts(ctx context.Context, relation entity.Relation) (semantics.RelationFacts, error) {
	source, err := s.ListByThought(ctx, relation.UserID, relation.SourceID)
	if err != nil {
		return semantics.RelationFacts{}, nil
	}
	target, err := s.ListByThought(ctx, relation.UserID, relation.TargetID)
	if err != nil {
		return semantics.RelationFacts{}, nil
	}
	facts := semantics.RelationFacts{BothThoughtsExist: true, SourceDegree: len(source), TargetDegree: len(target)}
	for _, row := range source {
		if row.SourceID == relation.SourceID && row.TargetID == relation.TargetID {
			facts.Duplicate = true
			break
		}
	}
	return facts, nil
}

func (s *relationStore) InsertManual(_ context.Context, relation entity.Relation) error {
	s.rows[relation.ID] = relation
	return nil
}

func (s *relationStore) Get(_ context.Context, userID, id uuid.UUID) (entity.Relation, error) {
	row, ok := s.rows[id]
	if !ok || row.UserID != userID {
		return entity.Relation{}, domain.ErrNotFound
	}
	return row, nil
}

func (s *relationStore) Update(ctx context.Context, userID, id uuid.UUID, similarity float64) (entity.Relation, error) {
	row, err := s.Get(ctx, userID, id)
	if err != nil {
		return entity.Relation{}, err
	}
	row.Similarity = similarity
	s.rows[id] = row
	return row, nil
}

func (s *relationStore) Delete(ctx context.Context, userID, id uuid.UUID) error {
	if _, err := s.Get(ctx, userID, id); err != nil {
		return err
	}
	delete(s.rows, id)
	return nil
}

func (s *relationStore) ListByThought(ctx context.Context, userID, thoughtID uuid.UUID) ([]entity.Relation, error) {
	if _, err := s.thoughts.Get(ctx, userID, thoughtID); err != nil {
		return nil, domain.ErrNotFound
	}
	var result []entity.Relation
	for _, row := range s.rows {
		if row.UserID == userID && (row.SourceID == thoughtID || row.TargetID == thoughtID) {
			result = append(result, row)
		}
	}
	slices.SortFunc(result, func(a, b entity.Relation) int {
		if byScore := cmp.Compare(b.Similarity, a.Similarity); byScore != 0 {
			return byScore
		}
		return slices.Compare(a.ID[:], b.ID[:])
	})
	return result, nil
}
