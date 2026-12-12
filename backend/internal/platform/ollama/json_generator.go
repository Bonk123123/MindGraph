package ollama

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"

	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/model"
)

type JSONGenerator struct {
	client   *http.Client
	endpoint string
	model    string
	settings GenerationSettings
}

type GenerationSettings struct {
	Temperature float64
	Think       bool
}

type message struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

func NewJSONGenerator(baseURL, model string, settings GenerationSettings) (*JSONGenerator, error) {
	client, endpoint, err := NewClient(baseURL, "/api/chat")
	if err != nil {
		return nil, err
	}
	return &JSONGenerator{
		client:   client,
		endpoint: endpoint,
		model:    model,
		settings: settings,
	}, nil
}

func (a *JSONGenerator) GenerateJSON(ctx context.Context, req model.JSONRequest) (string, error) {
	payload := struct {
		Model    string         `json:"model"`
		Messages []message      `json:"messages"`
		Format   map[string]any `json:"format"`
		Stream   bool           `json:"stream"`
		Think    bool           `json:"think"`
		Options  map[string]any `json:"options"`
	}{
		Model: a.model,
		Messages: []message{
			{Role: "system", Content: req.Instructions},
			{Role: "user", Content: req.Input},
		},
		Format:  req.Schema,
		Think:   a.settings.Think,
		Options: map[string]any{"temperature": a.settings.Temperature},
	}
	if req.MaxOutputTokens > 0 {
		payload.Options["num_predict"] = req.MaxOutputTokens
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return "", fmt.Errorf("encode Ollama %s request: %w", req.Task, err)
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, a.endpoint, bytes.NewReader(body))
	if err != nil {
		return "", fmt.Errorf("build Ollama %s request: %w", req.Task, err)
	}
	request.Header.Set(platformhttp.ContentTypeHeader, platformhttp.JSONContentType)
	response, err := a.client.Do(request)
	if err != nil {
		return "", fmt.Errorf("Ollama %s request: %w", req.Task, err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return "", fmt.Errorf("Ollama %s returned HTTP %d for model %q", req.Task, response.StatusCode, a.model)
	}

	var chat struct {
		Message    message `json:"message"`
		Done       bool    `json:"done"`
		DoneReason string  `json:"done_reason"`
	}
	if err := json.NewDecoder(response.Body).Decode(&chat); err != nil {
		return "", errors.New("invalid Ollama chat response")
	}
	if chat.DoneReason == "length" {
		return "", fmt.Errorf("incomplete Ollama %s response: generation limit reached", req.Task)
	}
	if !chat.Done {
		return "", fmt.Errorf("incomplete Ollama %s response", req.Task)
	}
	return chat.Message.Content, nil
}
