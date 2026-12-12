package extraction

import (
	"encoding/json"
	"errors"

	"MindGraph/internal/modules/thinking/application/dto"
)

var ErrMissingThoughts = errors.New("missing thoughts array")

func DecodeResponse(data []byte) ([]dto.ExtractedThought, error) {
	var response struct {
		Thoughts []struct {
			Title      string `json:"title"`
			Content    string `json:"content"`
			Type       string `json:"type"`
			SourceText string `json:"source_text"`
		} `json:"thoughts"`
	}
	if err := json.Unmarshal(data, &response); err != nil {
		return nil, err
	}
	if response.Thoughts == nil {
		return nil, ErrMissingThoughts
	}
	thoughts := make([]dto.ExtractedThought, len(response.Thoughts))
	for i, thought := range response.Thoughts {
		thoughts[i] = dto.ExtractedThought(thought)
	}
	return thoughts, nil
}
