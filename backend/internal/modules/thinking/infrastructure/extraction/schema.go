package extraction

import "MindGraph/internal/modules/thinking/application/dto"

func Schema() map[string]any {
	return map[string]any{
		"type":                 "object",
		"additionalProperties": false,
		"required":             []string{"thoughts"},
		"properties": map[string]any{
			"thoughts": map[string]any{
				"type": "array",
				"items": map[string]any{
					"type":                 "object",
					"additionalProperties": false,
					"required":             []string{"title", "content", "type", "source_text"},
					"properties":           thoughtProperties(),
				},
			},
		},
	}
}

func thoughtProperties() any {
	// Ollama's constrained decoder follows the serialized property order.
	// Keep it aligned with the examples in the extraction prompts.
	return struct {
		Title      map[string]any `json:"title"`
		Content    map[string]any `json:"content"`
		Type       map[string]any `json:"type"`
		SourceText map[string]any `json:"source_text"`
	}{
		Title:      map[string]any{"type": "string"},
		Content:    map[string]any{"type": "string"},
		Type:       map[string]any{"type": "string", "enum": dto.ThoughtTypes()},
		SourceText: map[string]any{"type": "string"},
	}
}
