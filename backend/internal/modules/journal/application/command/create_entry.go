package command

import (
	"context"
	"fmt"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/port"
	"MindGraph/internal/modules/journal/domain/entity"
)

type CreateEntryCommand struct {
	UserID  uuid.UUID
	Content string
}

type CreateEntryHandler struct {
	store port.EntryTransactions
}

func NewCreateEntryHandler(
	store port.EntryTransactions,
) *CreateEntryHandler {
	return &CreateEntryHandler{
		store: store,
	}
}

func (h *CreateEntryHandler) Execute(
	ctx context.Context,
	cmd CreateEntryCommand,
) (*entity.Entry, error) {
	entry, err := entity.NewEntry(
		cmd.UserID,
		cmd.Content,
	)

	if err != nil {
		return nil, err
	}

	err = h.store.WithinEntryCreation(ctx, func(writes port.EntryWrites) error {
		if err := writes.Create(ctx, entry); err != nil {
			return err
		}
		return writes.ScheduleExtraction(ctx, entry.UserID, entry.ID, entry.Version)
	})
	if err != nil {
		return nil, fmt.Errorf("create entry: %w", err)
	}

	return entry, nil
}
