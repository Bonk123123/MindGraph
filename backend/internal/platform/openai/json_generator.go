package openai

import (
	"context"
	"errors"
	"fmt"

	sdk "github.com/openai/openai-go/v4"
	"github.com/openai/openai-go/v4/responses"

	"MindGraph/internal/platform/model"
)

type JSONGenerator struct {
	client *sdk.Client
	model  string
}

func NewJSONGenerator(client *sdk.Client, model string) *JSONGenerator {
	return &JSONGenerator{client: client, model: model}
}

func (a *JSONGenerator) GenerateJSON(ctx context.Context, req model.JSONRequest) (string, error) {
	response, err := a.client.Responses.New(ctx, responses.ResponseNewParams{
		Model:           a.model,
		Instructions:    sdk.String(req.Instructions),
		Input:           responses.ResponseNewParamsInputUnion{OfString: sdk.String(req.Input)},
		Store:           sdk.Bool(false),
		MaxOutputTokens: sdk.Int(req.MaxOutputTokens),
		Text: responses.ResponseTextConfigParam{
			Format: responses.ResponseFormatTextConfigUnionParam{
				OfJSONSchema: &responses.ResponseFormatTextJSONSchemaConfigParam{
					Name:   req.SchemaName,
					Schema: req.Schema,
					Strict: sdk.Bool(true),
				},
			},
		},
	})
	if err != nil {
		// SDK API errors can include the original request body.
		var apiError *sdk.Error
		if errors.As(err, &apiError) {
			return "", fmt.Errorf("OpenAI %s returned HTTP %d", req.Task, apiError.StatusCode)
		}
		return "", fmt.Errorf("OpenAI %s request: %w", req.Task, err)
	}
	if response.Status != "completed" {
		return "", fmt.Errorf("OpenAI %s status: %s", req.Task, response.Status)
	}
	for _, item := range response.Output {
		if item.Type != "message" {
			continue
		}
		for _, part := range item.Content {
			if part.Type == "refusal" {
				return "", fmt.Errorf("OpenAI refused %s", req.Task)
			}
		}
	}

	return response.OutputText(), nil
}
