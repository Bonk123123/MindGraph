package query

import (
	"time"

	"MindGraph/internal/modules/journal/domain/entity"
)

func ApplyProcessingStatus(entry *entity.Entry, jobStatus *string, updatedAt *time.Time) {
	if jobStatus != nil {
		switch *jobStatus {
		case "pending", "retrying":
			entry.Status = entity.EntryPending
		case "running":
			entry.Status = entity.EntryProcessing
		case "completed":
			entry.Status = entity.EntryProcessed
		case "failed":
			entry.Status = entity.EntryFailed
		}
	}
	if updatedAt != nil && updatedAt.After(entry.UpdatedAt) {
		entry.UpdatedAt = *updatedAt
	}
}
