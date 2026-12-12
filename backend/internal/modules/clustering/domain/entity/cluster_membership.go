package entity

import (
	"time"

	"github.com/google/uuid"
)

type ClusterMembership struct {
	ClusterID uuid.UUID
	ThoughtID uuid.UUID
	Relevance float64
	CreatedAt time.Time
}
