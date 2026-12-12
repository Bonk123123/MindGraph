package entity

import (
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"MindGraph/internal/modules/clustering/domain"
)

type Cluster struct {
	ID          uuid.UUID
	UserID      uuid.UUID
	Title       string
	Description string
	Centroid    []float32
	Importance  float64
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

type Changes struct {
	Title       *string
	Description *string
	Importance  *float64
}

const (
	maxTitleRunes       = 200
	maxDescriptionRunes = 2000
)

func (c Changes) Normalize() (Changes, error) {
	if c == (Changes{}) {
		return Changes{}, domain.ErrInvalidChanges
	}
	if c.Title != nil {
		title := strings.TrimSpace(*c.Title)
		if !validText(title, maxTitleRunes) {
			return Changes{}, domain.ErrInvalidChanges
		}
		c.Title = &title
	}
	if c.Description != nil {
		description := strings.TrimSpace(*c.Description)
		if !validText(description, maxDescriptionRunes) {
			return Changes{}, domain.ErrInvalidChanges
		}
		c.Description = &description
	}
	if c.Importance != nil && !(*c.Importance >= 0 && *c.Importance <= 1) {
		return Changes{}, domain.ErrInvalidChanges
	}
	return c, nil
}

func validText(text string, limit int) bool {
	return text != "" && utf8.ValidString(text) && utf8.RuneCountInString(text) <= limit && !strings.ContainsRune(text, 0)
}
