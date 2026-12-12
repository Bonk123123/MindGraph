package ollama

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"

	platformhttp "MindGraph/internal/platform/http"
	platformollama "MindGraph/internal/platform/ollama"
)

const embedPath = "/api/embed"

type Embedder struct {
	client   *http.Client
	endpoint string
	model    string
}

func NewEmbedder(baseURL, model string) (*Embedder, error) {
	client, endpoint, err := platformollama.NewClient(baseURL, embedPath)
	if err != nil {
		return nil, err
	}
	return &Embedder{client: client, endpoint: endpoint, model: model}, nil
}

func (e *Embedder) Embed(ctx context.Context, texts []string) ([][]float32, string, error) {
	body, err := json.Marshal(struct {
		Model    string   `json:"model"`
		Input    []string `json:"input"`
		Truncate bool     `json:"truncate"`
	}{Model: e.model, Input: texts, Truncate: false})
	if err != nil {
		return nil, "", fmt.Errorf("encode Ollama embedding request: %w", err)
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, e.endpoint, bytes.NewReader(body))
	if err != nil {
		return nil, "", fmt.Errorf("build Ollama embedding request: %w", err)
	}
	req.Header.Set(platformhttp.ContentTypeHeader, platformhttp.JSONContentType)
	res, err := e.client.Do(req)
	if err != nil {
		return nil, "", fmt.Errorf("Ollama embedding request: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, "", fmt.Errorf("Ollama embedding returned HTTP %d for model %q", res.StatusCode, e.model)
	}

	var result struct {
		Model      string      `json:"model"`
		Embeddings [][]float32 `json:"embeddings"`
	}
	if err := json.NewDecoder(res.Body).Decode(&result); err != nil {
		return nil, "", fmt.Errorf("decode Ollama embedding response: %w", err)
	}
	return result.Embeddings, result.Model, nil
}
