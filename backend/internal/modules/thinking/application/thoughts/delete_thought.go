package thoughts

import (
	"context"

	"github.com/google/uuid"
)

func (s *Service) Delete(ctx context.Context, userID, id uuid.UUID) error {
	return s.write(ctx, userID, func(writes Writes) error {
		return writes.Thoughts.Delete(ctx, userID, id)
	})
}
