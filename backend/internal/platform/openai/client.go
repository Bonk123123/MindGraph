package openai

import (
	sdk "github.com/openai/openai-go/v4"
	"github.com/openai/openai-go/v4/option"
)

func NewClient(apiKey string) *sdk.Client {
	client := sdk.NewClient(option.WithAPIKey(apiKey), option.WithMaxRetries(0))
	return &client
}
