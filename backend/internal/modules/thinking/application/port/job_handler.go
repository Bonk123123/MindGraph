package port

import (
	"context"

	jobdomain "MindGraph/internal/modules/thinking/domain/job"
)

type JobHandler interface {
	Execute(context.Context, *jobdomain.ProcessingJob) error
}
