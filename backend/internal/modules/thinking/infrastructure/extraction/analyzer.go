package extraction

import (
	"context"
	"errors"
	"strconv"
	"strings"

	"MindGraph/internal/modules/thinking/application/dto"
	"MindGraph/internal/platform/model"
)

type ThoughtAnalyzer struct {
	generator model.JSONGenerator
	prompt    string
	maxTokens int64
}

func NewThoughtAnalyzer(generator model.JSONGenerator, prompt string, maxThoughts int, maxTokens int64) *ThoughtAnalyzer {
	prompt = strings.ReplaceAll(prompt, "{{max_thoughts}}", strconv.Itoa(maxThoughts))
	return &ThoughtAnalyzer{generator: generator, prompt: prompt, maxTokens: maxTokens}
}

func (a *ThoughtAnalyzer) Extract(ctx context.Context, content string) ([]dto.ExtractedThought, error) {
	output, err := a.generator.GenerateJSON(ctx, model.JSONRequest{
		Task: "extraction", Instructions: a.prompt, Input: content,
		SchemaName: "thought_extraction", Schema: Schema(), MaxOutputTokens: a.maxTokens,
	})
	if err != nil {
		return nil, err
	}
	thoughts, err := DecodeResponse([]byte(output))
	if err != nil && !errors.Is(err, ErrMissingThoughts) {
		return nil, errors.New("invalid extraction JSON")
	}
	return thoughts, err
}
