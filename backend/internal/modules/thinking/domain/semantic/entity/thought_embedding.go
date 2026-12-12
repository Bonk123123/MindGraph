package entity

import (
	"time"

	"github.com/google/uuid"
)

type ThoughtEmbedding struct {
	ThoughtID uuid.UUID
	Embedding Embedding
	CreatedAt time.Time
}
