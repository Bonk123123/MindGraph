package entity

import (
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain"
	"MindGraph/internal/modules/thinking/domain/valueobject"
)

type Thought struct {
	ID           uuid.UUID
	UserID       uuid.UUID
	EntryID      uuid.UUID
	Title        string
	Content      string
	Type         ThoughtType
	Origin       EntityOrigin
	ReviewStatus ReviewStatus
	SourceSpan   valueobject.SourceSpan
	Importance   float64
	CreatedAt    time.Time
	UpdatedAt    time.Time
}

func (t *Thought) TextChangedSince(previous *Thought) bool {
	return t.Title != previous.Title || t.Content != previous.Content
}

type Changes struct {
	Title        *string
	Content      *string
	Type         *ThoughtType
	ReviewStatus *ReviewStatus
	Importance   *float64
}

func (c Changes) Normalize() (Changes, error) {
	if c == (Changes{}) {
		return Changes{}, domain.ErrInvalidThought
	}
	if c.Title != nil {
		title := strings.TrimSpace(*c.Title)
		if !validTitle(title) {
			return Changes{}, domain.ErrInvalidThought
		}
		c.Title = &title
	}
	if c.Content != nil {
		content := strings.TrimSpace(*c.Content)
		if !validContent(content) {
			return Changes{}, domain.ErrInvalidThought
		}
		c.Content = &content
	}
	if c.Type != nil && !c.Type.IsValid() ||
		c.Importance != nil && !validImportance(*c.Importance) ||
		c.ReviewStatus != nil && !c.ReviewStatus.IsValid() {
		return Changes{}, domain.ErrInvalidThought
	}
	return c, nil
}

func NewAIThought(userID, entryID uuid.UUID, title, content string, thoughtType ThoughtType, span valueobject.SourceSpan) (*Thought, error) {
	return newThought(userID, entryID, title, content, thoughtType, span, OriginAI, ReviewPending)
}

func NewManualThought(userID, entryID uuid.UUID, title, content string, thoughtType ThoughtType, span valueobject.SourceSpan) (*Thought, error) {
	return newThought(userID, entryID, title, content, thoughtType, span, OriginManual, ReviewAccepted)
}

func newThought(userID, entryID uuid.UUID, title, content string, thoughtType ThoughtType, span valueobject.SourceSpan, origin EntityOrigin, review ReviewStatus) (*Thought, error) {
	if userID == uuid.Nil || entryID == uuid.Nil {
		return nil, errors.New("invalid thought owner or entry")
	}
	title = strings.TrimSpace(title)
	content = strings.TrimSpace(content)
	if !validTitle(title) {
		return nil, errors.New("invalid thought title")
	}
	if !validContent(content) {
		return nil, errors.New("invalid thought content")
	}
	if !thoughtType.IsValid() {
		return nil, errors.New("invalid thought type")
	}
	if span.StartOffset < 0 || span.EndOffset <= span.StartOffset || span.EntryVersion <= 0 {
		return nil, errors.New("invalid source span")
	}

	now := time.Now().UTC()
	return &Thought{
		ID: uuid.New(), UserID: userID, EntryID: entryID,
		Title: title, Content: content, Type: thoughtType, SourceSpan: span,
		Origin: origin, ReviewStatus: review, Importance: defaultImportance,
		CreatedAt: now, UpdatedAt: now,
	}, nil
}

func validTitle(title string) bool {
	return title != "" && utf8.ValidString(title) && utf8.RuneCountInString(title) <= maxTitleRunes && !strings.ContainsRune(title, 0)
}

func validContent(content string) bool {
	return content != "" && utf8.ValidString(content) && utf8.RuneCountInString(content) <= maxContentRunes && !strings.ContainsRune(content, 0)
}

func validImportance(value float64) bool {
	return value >= minImportance && value <= maxImportance
}
