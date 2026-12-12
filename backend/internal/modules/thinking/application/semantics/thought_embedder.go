package semantics

import (
	"context"
	"errors"
	"fmt"
	"time"

	thought "MindGraph/internal/modules/thinking/domain/entity"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type Embedder interface {
	// Embed returns one vector per text, in input order, and the model used.
	Embed(ctx context.Context, texts []string) (vectors [][]float32, model string, err error)
}

type ThoughtEmbedder struct {
	embedder Embedder
}

func NewThoughtEmbedder(embedder Embedder) *ThoughtEmbedder {
	return &ThoughtEmbedder{embedder: embedder}
}

func (e *ThoughtEmbedder) EmbedThoughts(ctx context.Context, thoughts []*thought.Thought) ([]entity.ThoughtEmbedding, error) {
	if len(thoughts) == 0 {
		return nil, nil
	}
	texts := make([]string, len(thoughts))
	for i, t := range thoughts {
		texts[i] = t.Title + "\n\n" + t.Content
	}
	vectors, model, err := e.embedder.Embed(ctx, texts)
	if err != nil {
		return nil, err
	}
	if len(vectors) != len(thoughts) {
		return nil, errors.New("embedding response has an invalid vector count")
	}
	dimensions := len(vectors[0])

	now := time.Now().UTC()
	embeddings := make([]entity.ThoughtEmbedding, len(thoughts))
	for i, vector := range vectors {
		if len(vector) != dimensions {
			return nil, fmt.Errorf("embedding %d has inconsistent dimensions", i+1)
		}
		embedding, err := entity.NewEmbedding(model, vector)
		if err != nil {
			return nil, fmt.Errorf("embedding %d: %w", i+1, err)
		}
		embeddings[i] = entity.ThoughtEmbedding{
			ThoughtID: thoughts[i].ID,
			Embedding: embedding,
			CreatedAt: now,
		}
	}
	return embeddings, nil
}
