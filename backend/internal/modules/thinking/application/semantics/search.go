package semantics

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"

	thought "MindGraph/internal/modules/thinking/domain/entity"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

var (
	ErrInvalidSearch   = errors.New("invalid search parameters")
	ErrSearchEmbedding = errors.New("search embedding unavailable")
)

type SearchHit struct {
	Thought    *thought.Thought
	Similarity *float64
}

type SearchRepository interface {
	Search(ctx context.Context, userID uuid.UUID, query string, embedding entity.Embedding, limit int) ([]SearchHit, error)
}

type QueryEmbedding func(context.Context, string) (entity.Embedding, error)

type Search struct {
	repo  SearchRepository
	embed QueryEmbedding
}

func NewSearch(repo SearchRepository, embed QueryEmbedding) *Search {
	return &Search{repo: repo, embed: embed}
}

func (s *Search) Execute(ctx context.Context, userID uuid.UUID, query, mode string, limit int) ([]SearchHit, error) {
	query = strings.TrimSpace(query)
	if query == "" || strings.ContainsRune(query, 0) || utf8.RuneCountInString(query) > 2000 ||
		limit < 1 || limit > 100 || (mode != "hybrid" && mode != "text") {
		return nil, ErrInvalidSearch
	}
	var embedding entity.Embedding
	if mode == "hybrid" {
		var err error
		embedding, err = s.embed(ctx, query)
		if err != nil {
			return nil, fmt.Errorf("%w: %w", ErrSearchEmbedding, err)
		}
	}
	return s.repo.Search(ctx, userID, query, embedding, limit)
}
