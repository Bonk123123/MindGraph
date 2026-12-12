package thoughts

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/entity"
)

func (s *Service) ListByEntry(ctx context.Context, userID, entryID uuid.UUID) ([]*entity.Thought, error) {
	if _, err := s.entry(ctx, userID, entryID); err != nil {
		return nil, err
	}
	return s.thoughts.ListByEntry(ctx, userID, entryID)
}
