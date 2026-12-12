package port

import (
	"context"

	"MindGraph/internal/modules/thinking/application/dto"
)

type ThoughtAnalyzer interface {
	Extract(ctx context.Context, content string) ([]dto.ExtractedThought, error)
}
