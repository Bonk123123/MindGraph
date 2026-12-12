package command

import (
	"context"

	"github.com/google/uuid"

	jobdomain "MindGraph/internal/modules/thinking/domain/job"
)

func ScheduleExtraction(ctx context.Context, save func(context.Context, *jobdomain.ProcessingJob) error, userID, entryID uuid.UUID, version, maxAttempts int) error {
	job := jobdomain.NewExtractThoughtsJob(userID, entryID, version)
	job.MaxAttempts = maxAttempts
	return save(ctx, job)
}
