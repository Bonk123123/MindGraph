package command

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/domain/entity"
)

type EntryReader interface {
	List(context.Context, uuid.UUID, int, int) ([]*entity.Entry, error)
	GetByID(context.Context, uuid.UUID, uuid.UUID) (*entity.Entry, error)
}

type Mutation struct {
	Get                func(context.Context, uuid.UUID, uuid.UUID) (*entity.Entry, error)
	Update             func(context.Context, *entity.Entry) error
	Delete             func(context.Context, uuid.UUID, uuid.UUID) error
	ScheduleExtraction func(context.Context, uuid.UUID, uuid.UUID, int) error
	DiscardDrafts      func(context.Context, uuid.UUID, uuid.UUID, int) error
	RefreshGraph       func(context.Context, uuid.UUID) error
}

type MutationScope func(context.Context, uuid.UUID, func(Mutation) error) error

type Entries struct {
	EntryReader
	within MutationScope
}

func NewEntries(reader EntryReader, within MutationScope) *Entries {
	return &Entries{EntryReader: reader, within: within}
}

func (s *Entries) Update(ctx context.Context, userID, entryID uuid.UUID, content string) (*entity.Entry, error) {
	var entry *entity.Entry
	err := s.within(ctx, userID, func(writes Mutation) error {
		var err error
		entry, err = writes.Get(ctx, userID, entryID)
		if err != nil || entry.Content == content {
			return err
		}
		if err := entry.UpdateContent(content); err != nil {
			return err
		}
		entry.Status = entity.EntryPending
		if err := writes.Update(ctx, entry); err != nil {
			return err
		}
		if err := writes.ScheduleExtraction(ctx, userID, entryID, entry.Version); err != nil {
			return err
		}
		if err := writes.DiscardDrafts(ctx, userID, entryID, entry.Version); err != nil {
			return err
		}
		if err := writes.RefreshGraph(ctx, userID); err != nil {
			return err
		}
		entry, err = writes.Get(ctx, userID, entryID)
		return err
	})
	return entry, err
}

func (s *Entries) Delete(ctx context.Context, userID, entryID uuid.UUID) error {
	return s.within(ctx, userID, func(writes Mutation) error {
		if err := writes.Delete(ctx, userID, entryID); err != nil {
			return err
		}
		return writes.RefreshGraph(ctx, userID)
	})
}
