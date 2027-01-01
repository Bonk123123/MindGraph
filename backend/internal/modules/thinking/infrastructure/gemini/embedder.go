package gemini

import (
	"context"
	"strings"

	"MindGraph/internal/platform/gemini"
)

type Embedder struct {
	client *gemini.Client
	model  string
}

func NewEmbedder(client *gemini.Client, model string) *Embedder {
	return &Embedder{client: client, model: model}
}

func (e *Embedder) Embed(ctx context.Context, texts []string) ([][]float32, string, error) {
	documents := make([]string, len(texts))
	for i, text := range texts {
		title, body, ok := strings.Cut(text, "\n\n")
		if !ok {
			title, body = "none", text
		}
		documents[i] = "title: " + title + " | text: " + body
	}
	return e.embed(ctx, documents)
}

func (e *Embedder) EmbedQuery(ctx context.Context, query string) ([][]float32, string, error) {
	return e.embed(ctx, []string{"task: search result | query: " + query})
}

func (e *Embedder) embed(ctx context.Context, inputs []string) ([][]float32, string, error) {
	const batchSize = 50
	vectors := make([][]float32, 0, len(inputs))
	for start := 0; start < len(inputs); start += batchSize {
		end := min(start+batchSize, len(inputs))
		batch, err := e.client.EmbedBatch(ctx, e.model, inputs[start:end])
		if err != nil {
			return nil, "", err
		}
		vectors = append(vectors, batch...)
	}
	return vectors, e.model, nil
}
