package entity

import (
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
)

var (
	ErrEmptyContent   = errors.New("entry content is empty")
	ErrContentTooLong = errors.New("entry content is too long")
	ErrInvalidContent = errors.New("entry content must be valid UTF-8 without null characters")
	ErrInvalidUser    = errors.New("invalid user id")
	ErrNotFound       = errors.New("entry not found")
)

type Entry struct {
	ID        uuid.UUID
	UserID    uuid.UUID
	Content   string
	Status    EntryStatus
	Version   int
	CreatedAt time.Time
	UpdatedAt time.Time
}

func NewEntry(
	userID uuid.UUID,
	content string,
) (*Entry, error) {
	if userID == uuid.Nil {
		return nil, ErrInvalidUser
	}

	if err := validateContent(content); err != nil {
		return nil, err
	}

	now := time.Now().UTC()

	return &Entry{
		ID:        uuid.New(),
		UserID:    userID,
		Content:   content,
		Status:    EntryPending,
		Version:   initialVersion,
		CreatedAt: now,
		UpdatedAt: now,
	}, nil
}

func validateContent(content string) error {
	if !utf8.ValidString(content) || strings.ContainsRune(content, 0) {
		return ErrInvalidContent
	}
	if strings.TrimSpace(content) == "" {
		return ErrEmptyContent
	}

	if utf8.RuneCountInString(content) > maxEntryRunes {
		return ErrContentTooLong
	}

	return nil
}

func (e *Entry) UpdateContent(content string) error {
	if err := validateContent(content); err != nil {
		return err
	}

	e.Content = content
	e.Version++
	e.Status = EntryOutdated
	e.UpdatedAt = time.Now().UTC()

	return nil
}
