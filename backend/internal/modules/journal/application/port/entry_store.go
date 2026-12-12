package port

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/domain/entity"
)

type EntryWrites struct {
	Create             func(context.Context, *entity.Entry) error
	ScheduleExtraction func(context.Context, uuid.UUID, uuid.UUID, int) error
}

type EntryTransactions interface {
	WithinEntryCreation(context.Context, func(EntryWrites) error) error
}
