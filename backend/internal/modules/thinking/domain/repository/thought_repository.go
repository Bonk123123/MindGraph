package repository

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/entity"
)

type ThoughtRepository interface {
	Insert(context.Context, *entity.Thought) error
	Get(ctx context.Context, userID, id uuid.UUID) (*entity.Thought, error)
	ListByEntry(ctx context.Context, userID, entryID uuid.UUID) ([]*entity.Thought, error)
	Update(ctx context.Context, userID, id uuid.UUID, changes entity.Changes) (*entity.Thought, error)
	Delete(ctx context.Context, userID, id uuid.UUID) error
}
