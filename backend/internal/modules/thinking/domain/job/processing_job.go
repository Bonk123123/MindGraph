package job

import (
	"errors"
	"time"

	"github.com/google/uuid"
)

var ErrNoLockToken = errors.New("job has no lock token")

type ProcessingJob struct {
	ID           uuid.UUID
	UserID       uuid.UUID
	EntryID      uuid.UUID
	EntryVersion int
	Type         JobType
	Status       JobStatus
	Attempts     int
	MaxAttempts  int
	LastError    *string
	ScheduledAt  time.Time
	StartedAt    *time.Time
	FinishedAt   *time.Time
	LockedUntil  *time.Time
	LockToken    *uuid.UUID
	CreatedAt    time.Time
	UpdatedAt    time.Time
}

func NewExtractThoughtsJob(
	userID uuid.UUID,
	entryID uuid.UUID,
	entryVersion int,
) *ProcessingJob {
	now := time.Now().UTC()

	return &ProcessingJob{
		ID:           uuid.New(),
		UserID:       userID,
		EntryID:      entryID,
		EntryVersion: entryVersion,
		Type:         JobExtractThoughts,
		Status:       JobPending,
		Attempts:     0,
		MaxAttempts:  defaultMaxAttempts,
		ScheduledAt:  now,
		CreatedAt:    now,
		UpdatedAt:    now,
	}
}
