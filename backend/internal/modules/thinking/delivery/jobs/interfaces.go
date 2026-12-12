package jobs

import (
	"context"

	jobdomain "MindGraph/internal/modules/thinking/domain/job"
)

type JobProcessor interface {
	Process(context.Context, *jobdomain.ProcessingJob) error
	RecordFailure(context.Context, *jobdomain.ProcessingJob, error) error
}
