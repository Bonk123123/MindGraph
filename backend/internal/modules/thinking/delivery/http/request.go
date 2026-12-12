package http

import "MindGraph/internal/modules/thinking/domain/entity"

type createRequest struct {
	Title       string             `json:"title"`
	Content     string             `json:"content"`
	Type        entity.ThoughtType `json:"type"`
	SourceStart *int               `json:"source_start"`
	SourceEnd   *int               `json:"source_end"`
}

type updateRequest struct {
	Title        *string              `json:"title"`
	Content      *string              `json:"content"`
	Type         *entity.ThoughtType  `json:"type"`
	ReviewStatus *entity.ReviewStatus `json:"review_status"`
	Importance   *float64             `json:"importance"`
}
