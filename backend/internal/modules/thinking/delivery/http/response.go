package http

import (
	"time"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/domain/entity"
)

type thoughtResponse struct {
	ID           uuid.UUID           `json:"id"`
	EntryID      uuid.UUID           `json:"entry_id"`
	Title        string              `json:"title"`
	Content      string              `json:"content"`
	Type         entity.ThoughtType  `json:"type"`
	Origin       entity.EntityOrigin `json:"origin"`
	ReviewStatus entity.ReviewStatus `json:"review_status"`
	Importance   float64             `json:"importance"`
	SourceStart  int                 `json:"source_start"`
	SourceEnd    int                 `json:"source_end"`
	EntryVersion int                 `json:"entry_version"`
	CreatedAt    time.Time           `json:"created_at"`
	UpdatedAt    time.Time           `json:"updated_at"`
}

func responseOf(t *entity.Thought) thoughtResponse {
	return thoughtResponse{
		ID: t.ID, EntryID: t.EntryID, Title: t.Title, Content: t.Content,
		Type: t.Type, Origin: t.Origin, ReviewStatus: t.ReviewStatus, Importance: t.Importance,
		SourceStart: t.SourceSpan.StartOffset, SourceEnd: t.SourceSpan.EndOffset,
		EntryVersion: t.SourceSpan.EntryVersion, CreatedAt: t.CreatedAt, UpdatedAt: t.UpdatedAt,
	}
}
