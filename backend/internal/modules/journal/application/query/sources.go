package query

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/contract"
	"MindGraph/internal/modules/journal/domain/entity"
)

type SourceStore interface {
	FindSource(context.Context, uuid.UUID, uuid.UUID) (contract.Source, error)
	LockVersion(context.Context, uuid.UUID, uuid.UUID) (int, error)
	LockMatchingVersion(context.Context, uuid.UUID, uuid.UUID, int) (bool, error)
}

type Sources struct {
	store SourceStore
}

func NewSources(store SourceStore) *Sources {
	return &Sources{store: store}
}

func (s *Sources) Source(ctx context.Context, userID, entryID uuid.UUID) (contract.Source, error) {
	source, err := s.store.FindSource(ctx, userID, entryID)
	if errors.Is(err, entity.ErrNotFound) {
		err = contract.ErrSourceNotFound
	}
	return source, err
}

func (s *Sources) LockForExtraction(ctx context.Context, userID, entryID uuid.UUID) (int, error) {
	version, err := s.store.LockVersion(ctx, userID, entryID)
	if errors.Is(err, entity.ErrNotFound) {
		err = contract.ErrSourceNotFound
	}
	return version, err
}

func (s *Sources) LockMatchingVersion(ctx context.Context, userID, entryID uuid.UUID, version int) (bool, error) {
	return s.store.LockMatchingVersion(ctx, userID, entryID, version)
}
