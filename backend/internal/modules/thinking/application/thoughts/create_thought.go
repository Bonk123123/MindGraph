package thoughts

import (
	"context"
	"unicode/utf8"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain"
	"MindGraph/internal/modules/thinking/domain/entity"
	"MindGraph/internal/modules/thinking/domain/valueobject"
)

type CreateThought struct {
	Title       string
	Content     string
	Type        entity.ThoughtType
	StartOffset int
	EndOffset   int
}

func (s *Service) Create(ctx context.Context, userID, entryID uuid.UUID, input CreateThought) (*entity.Thought, error) {
	entry, err := s.entry(ctx, userID, entryID)
	if err != nil {
		return nil, err
	}
	if input.EndOffset > utf8.RuneCountInString(entry.Content) {
		return nil, domain.ErrInvalidThought
	}
	thought, err := entity.NewManualThought(userID, entryID, input.Title, input.Content, input.Type, valueobject.SourceSpan{
		StartOffset:  input.StartOffset,
		EndOffset:    input.EndOffset,
		EntryVersion: entry.Version,
	})
	if err != nil {
		return nil, domain.ErrInvalidThought
	}
	err = s.write(ctx, userID, func(writes Writes) error {
		matches, err := writes.VerifyVersion(ctx, userID, entryID, thought.SourceSpan.EntryVersion)
		if err != nil {
			return err
		}
		if !matches {
			return domain.ErrEntryChanged
		}
		return writes.Thoughts.Insert(ctx, thought)
	})
	if err != nil {
		return nil, err
	}
	return thought, nil
}
