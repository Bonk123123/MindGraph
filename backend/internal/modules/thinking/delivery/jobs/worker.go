package jobs

import (
	"context"
	"log/slog"
	"time"

	jobdomain "MindGraph/internal/modules/thinking/domain/job"
)

type Worker struct {
	processor      JobProcessor
	logger         *slog.Logger
	jobTimeout     time.Duration
	failureTimeout time.Duration
}

func NewWorker(processor JobProcessor, logger *slog.Logger, jobTimeout, failureTimeout time.Duration) *Worker {
	return &Worker{processor: processor, logger: logger, jobTimeout: jobTimeout, failureTimeout: failureTimeout}
}

func (w *Worker) Execute(ctx context.Context, job *jobdomain.ProcessingJob) {
	jobCtx, cancel := context.WithTimeout(ctx, w.jobTimeout)
	defer cancel()

	w.logger.Info("job started", "job_id", job.ID, "type", job.Type, "attempt", job.Attempts)
	if err := w.processor.Process(jobCtx, job); err != nil {
		w.logger.Error("job processing failed", "job_id", job.ID, "error", err)
		failureCtx, stop := context.WithTimeout(context.WithoutCancel(ctx), w.failureTimeout)
		defer stop()
		if err := w.processor.RecordFailure(failureCtx, job, err); err != nil {
			w.logger.Error("failed to record job failure", "job_id", job.ID, "error", err)
		}
		return
	}
	w.logger.Info("job handled", "job_id", job.ID)
}
