package thoughts

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/contract"
	"MindGraph/internal/modules/thinking/application/port"
	"MindGraph/internal/modules/thinking/domain"
	"MindGraph/internal/modules/thinking/domain/repository"
)

type Service struct {
	entries  port.EntryReader
	thoughts repository.ThoughtRepository
	within   WriteScope
}

type WriteScope func(context.Context, uuid.UUID, func(Writes) error) error

type Writes struct {
	Thoughts       repository.ThoughtRepository
	VerifyVersion  func(context.Context, uuid.UUID, uuid.UUID, int) (bool, error)
	InvalidateText func(context.Context, uuid.UUID, uuid.UUID) error
	RefreshGraph   func(context.Context, uuid.UUID) error
}

func NewService(entries port.EntryReader, thoughts repository.ThoughtRepository, within WriteScope) *Service {
	return &Service{entries: entries, thoughts: thoughts, within: within}
}

func (s *Service) write(ctx context.Context, userID uuid.UUID, run func(Writes) error) error {
	return s.within(ctx, userID, func(writes Writes) error {
		if err := run(writes); err != nil {
			return err
		}
		return writes.RefreshGraph(ctx, userID)
	})
}

func (s *Service) entry(ctx context.Context, userID, entryID uuid.UUID) (contract.Source, error) {
	entry, err := s.entries.Source(ctx, userID, entryID)
	if errors.Is(err, contract.ErrSourceNotFound) {
		return contract.Source{}, domain.ErrNotFound
	}
	return entry, err
}
