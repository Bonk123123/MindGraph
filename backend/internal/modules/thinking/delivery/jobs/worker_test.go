package jobs

import (
	"context"
	"errors"
	"log/slog"
	"testing"
	"time"

	jobdomain "MindGraph/internal/modules/thinking/domain/job"
)

func TestWorkerRecordsFailureAfterContextCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	job := &jobdomain.ProcessingJob{}
	processor := &failingProcessor{cancel: cancel}
	worker := NewWorker(processor, slog.New(slog.DiscardHandler), time.Minute, time.Second)

	worker.Execute(ctx, job)

	if processor.recordedJob != job || !errors.Is(processor.cause, context.Canceled) {
		t.Fatalf("recorded job = %p, cause = %v", processor.recordedJob, processor.cause)
	}
	if processor.recordingError != nil || !processor.recordingDeadline {
		t.Fatalf("failure context error = %v, has deadline = %v", processor.recordingError, processor.recordingDeadline)
	}
}

type failingProcessor struct {
	cancel            context.CancelFunc
	recordedJob       *jobdomain.ProcessingJob
	cause             error
	recordingError    error
	recordingDeadline bool
}

func (p *failingProcessor) Process(ctx context.Context, _ *jobdomain.ProcessingJob) error {
	p.cancel()
	return ctx.Err()
}

func (p *failingProcessor) RecordFailure(ctx context.Context, job *jobdomain.ProcessingJob, cause error) error {
	p.recordedJob = job
	p.cause = cause
	p.recordingError = ctx.Err()
	_, p.recordingDeadline = ctx.Deadline()
	return nil
}
