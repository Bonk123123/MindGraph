package gemini

import (
	"context"
	"errors"
)

const Dimensions = 768

func (c *Client) EmbedBatch(ctx context.Context, model string, texts []string) ([][]float32, error) {
	type request struct {
		Model   string         `json:"model"`
		Content content        `json:"content"`
		Config  map[string]any `json:"embedContentConfig"`
	}
	requests := make([]request, len(texts))
	for i, text := range texts {
		requests[i] = request{
			Model:   "models/" + model,
			Content: textContent(text),
			Config:  map[string]any{"outputDimensionality": Dimensions, "autoTruncate": false},
		}
	}
	var response struct {
		Embeddings []struct {
			Values []float32 `json:"values"`
		} `json:"embeddings"`
	}
	if err := c.post(ctx, model, "batchEmbedContents", map[string]any{"requests": requests}, &response); err != nil {
		return nil, err
	}
	if len(response.Embeddings) != len(texts) {
		return nil, errors.New("Gemini embedding response has an invalid vector count")
	}
	vectors := make([][]float32, len(texts))
	for i, embedding := range response.Embeddings {
		if len(embedding.Values) != Dimensions {
			return nil, errors.New("Gemini embedding response has invalid dimensions")
		}
		vectors[i] = embedding.Values
	}
	return vectors, nil
}
