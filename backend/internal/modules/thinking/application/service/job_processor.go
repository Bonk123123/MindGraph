package service

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/contract"
	"MindGraph/internal/modules/thinking/application/port"
	jobdomain "MindGraph/internal/modules/thinking/domain/job"
)

type JobFailures interface {
	Retry(context.Context, uuid.UUID, uuid.UUID, string, time.Time) error
	Fail(context.Context, uuid.UUID, uuid.UUID, string) error
	Cancel(context.Context, uuid.UUID, uuid.UUID) error
}

type JobProcessor struct {
	handlers  map[jobdomain.JobType]port.JobHandler
	failures  JobFailures
	retryBase time.Duration
	retryMax  time.Duration
}

func NewJobProcessor(handlers map[jobdomain.JobType]port.JobHandler, failures JobFailures, retryBase, retryMax time.Duration) *JobProcessor {
	return &JobProcessor{handlers: handlers, failures: failures, retryBase: retryBase, retryMax: retryMax}
}

func (p *JobProcessor) Process(ctx context.Context, job *jobdomain.ProcessingJob) error {
	handler, ok := p.handlers[job.Type]
	if !ok {
		return fmt.Errorf("unknown job type: %s", job.Type)
	}
	return handler.Execute(ctx, job)
}

func (p *JobProcessor) RecordFailure(ctx context.Context, job *jobdomain.ProcessingJob, cause error) error {
	if job.LockToken == nil {
		return jobdomain.ErrNoLockToken
	}
	if errors.Is(cause, contract.ErrSourceNotFound) || errors.Is(cause, port.ErrOutdatedEntry) {
		return p.failures.Cancel(ctx, job.ID, *job.LockToken)
	}
	if job.Attempts >= job.MaxAttempts {
		return p.failures.Fail(ctx, job.ID, *job.LockToken, cause.Error())
	}
	delay := p.retryBase
	for attempt := 1; attempt < job.Attempts && delay < p.retryMax; attempt++ {
		delay = min(delay*2, p.retryMax)
	}
	return p.failures.Retry(ctx, job.ID, *job.LockToken, cause.Error(), time.Now().UTC().Add(delay))
}
