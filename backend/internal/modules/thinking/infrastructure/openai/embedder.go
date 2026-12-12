package openai

import (
	"context"
	"errors"
	"fmt"

	sdk "github.com/openai/openai-go/v4"
)

type Embedder struct {
	client *sdk.Client
	model  string
}

func NewEmbedder(client *sdk.Client, model string) *Embedder {
	return &Embedder{client: client, model: model}
}

func (e *Embedder) Embed(ctx context.Context, texts []string) ([][]float32, string, error) {
	response, err := e.client.Embeddings.New(ctx, sdk.EmbeddingNewParams{
		Model:          e.model,
		Input:          sdk.EmbeddingNewParamsInputUnion{OfArrayOfStrings: texts},
		EncodingFormat: sdk.EmbeddingNewParamsEncodingFormatFloat,
	})
	if err != nil {
		// Avoid including the request body in worker logs.
		var apiError *sdk.Error
		if errors.As(err, &apiError) {
			return nil, "", fmt.Errorf("OpenAI embedding returned HTTP %d", apiError.StatusCode)
		}
		return nil, "", fmt.Errorf("OpenAI embedding request: %w", err)
	}
	if len(response.Data) != len(texts) {
		return nil, "", errors.New("OpenAI embedding response has an invalid vector count")
	}
	vectors := make([][]float32, len(texts))
	for _, item := range response.Data {
		if !item.JSON.Index.Valid() || item.Index < 0 || item.Index >= int64(len(vectors)) || vectors[item.Index] != nil {
			return nil, "", errors.New("OpenAI embedding response has an invalid vector index")
		}
		values := item.Embedding.OfFloatArray
		vector := make([]float32, len(values))
		for i, x := range values {
			vector[i] = float32(x)
		}
		vectors[item.Index] = vector
	}
	return vectors, response.Model, nil
}
