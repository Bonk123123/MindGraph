package thoughts

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/entity"
)

func (s *Service) Update(ctx context.Context, userID, id uuid.UUID, changes entity.Changes) (*entity.Thought, error) {
	normalized, err := changes.Normalize()
	if err != nil {
		return nil, err
	}
	var updated *entity.Thought
	err = s.write(ctx, userID, func(writes Writes) error {
		previous, err := writes.Thoughts.Get(ctx, userID, id)
		if err != nil {
			return err
		}
		updated, err = writes.Thoughts.Update(ctx, userID, id, normalized)
		if err != nil {
			return err
		}
		if updated.TextChangedSince(previous) {
			return writes.InvalidateText(ctx, userID, id)
		}
		return nil
	})
	return updated, err
}
