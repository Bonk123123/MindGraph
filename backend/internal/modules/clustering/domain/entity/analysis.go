package entity

import (
	"strings"

	"MindGraph/internal/modules/clustering/domain"
)

type Analysis struct {
	ShouldCreate bool
	Title        string
	Description  string
}

func (a Analysis) Normalize() (Analysis, error) {
	if !a.ShouldCreate {
		return Analysis{}, nil
	}
	a.Title = strings.TrimSpace(a.Title)
	a.Description = strings.TrimSpace(a.Description)
	if !validText(a.Title, maxTitleRunes) || !validText(a.Description, maxDescriptionRunes) {
		return Analysis{}, domain.ErrInvalidChanges
	}
	return a, nil
}
