package gemini

import (
	"context"
	"fmt"
	"strings"

	"MindGraph/internal/platform/model"
)

type JSONGenerator struct {
	client *Client
	model  string
}

func NewJSONGenerator(client *Client, model string) *JSONGenerator {
	return &JSONGenerator{client: client, model: model}
}

func (g *JSONGenerator) GenerateJSON(ctx context.Context, req model.JSONRequest) (string, error) {
	payload := map[string]any{
		"systemInstruction": textContent(req.Instructions),
		"contents":          []content{textContent(req.Input)},
		"generationConfig": map[string]any{
			"maxOutputTokens": req.MaxOutputTokens,
			"responseFormat": map[string]any{
				"text": map[string]any{"mimeType": "APPLICATION_JSON", "schema": req.Schema},
			},
		},
	}
	var response struct {
		Candidates []struct {
			Content      content `json:"content"`
			FinishReason string  `json:"finishReason"`
		} `json:"candidates"`
	}
	if err := g.client.post(ctx, g.model, "generateContent", payload, &response); err != nil {
		return "", err
	}
	if len(response.Candidates) != 1 || response.Candidates[0].FinishReason != "STOP" {
		return "", fmt.Errorf("incomplete Gemini %s response", req.Task)
	}
	var output strings.Builder
	for _, part := range response.Candidates[0].Content.Parts {
		if !part.Thought {
			output.WriteString(part.Text)
		}
	}
	if strings.TrimSpace(output.String()) == "" {
		return "", fmt.Errorf("empty Gemini %s response", req.Task)
	}
	return output.String(), nil
}
