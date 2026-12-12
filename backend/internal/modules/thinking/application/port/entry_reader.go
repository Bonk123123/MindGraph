package port

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/contract"
)

type EntryReader interface {
	Source(ctx context.Context, userID, entryID uuid.UUID) (contract.Source, error)
}
