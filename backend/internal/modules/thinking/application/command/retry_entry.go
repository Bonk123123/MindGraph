package command

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/contract"
	"MindGraph/internal/modules/thinking/application/port"
)

var (
	ErrEntryNotRetryable  = errors.New("current entry version has no failed extraction to retry")
	ErrRetryEntryNotFound = errors.New("entry not found")
)

type RetryWrites struct {
	Entries port.EntryReader
	Reset   func(context.Context, uuid.UUID, uuid.UUID, int) (bool, error)
}

type RetryScope func(context.Context, uuid.UUID, func(RetryWrites) error) error

type RetryEntry struct {
	within RetryScope
}

func NewRetryEntry(within RetryScope) *RetryEntry { return &RetryEntry{within: within} }

func (s *RetryEntry) Execute(ctx context.Context, userID, entryID uuid.UUID) error {
	return s.within(ctx, userID, func(writes RetryWrites) error {
		entry, err := writes.Entries.Source(ctx, userID, entryID)
		if errors.Is(err, contract.ErrSourceNotFound) {
			return ErrRetryEntryNotFound
		}
		if err != nil {
			return err
		}
		reset, err := writes.Reset(ctx, userID, entryID, entry.Version)
		if err == nil && !reset {
			return ErrEntryNotRetryable
		}
		return err
	})
}
