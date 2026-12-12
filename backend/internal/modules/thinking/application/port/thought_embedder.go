package port

import (
	"context"

	thought "MindGraph/internal/modules/thinking/domain/entity"
	semantic "MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type ThoughtEmbedder interface {
	EmbedThoughts(ctx context.Context, thoughts []*thought.Thought) ([]semantic.ThoughtEmbedding, error)
}
