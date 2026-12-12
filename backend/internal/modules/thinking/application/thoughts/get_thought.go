package thoughts

import (
	"context"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/entity"
)

func (s *Service) Get(ctx context.Context, userID, id uuid.UUID) (*entity.Thought, error) {
	return s.thoughts.Get(ctx, userID, id)
}
