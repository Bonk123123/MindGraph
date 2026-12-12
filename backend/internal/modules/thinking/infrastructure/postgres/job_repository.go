package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	jobdomain "MindGraph/internal/modules/thinking/domain/job"
	platform "MindGraph/internal/platform/postgres"
)

type JobRepository struct {
	db platform.DBTX
}

func NewJobRepository(
	db platform.DBTX,
) *JobRepository {
	return &JobRepository{db: db}
}

func (r *JobRepository) Create(
	ctx context.Context,
	job *jobdomain.ProcessingJob,
) error {
	const query = `
        INSERT INTO processing_jobs (
            id,
            user_id,
            entry_id,
            entry_version,
            type,
            status,
            attempts,
            max_attempts,
            scheduled_at,
            created_at,
            updated_at
        )
        VALUES (
            $1, $2, $3, $4, $5, $6,
            $7, $8, $9, $10, $11
        )
    `

	_, err := r.db.Exec(
		ctx,
		query,
		job.ID,
		job.UserID,
		job.EntryID,
		job.EntryVersion,
		job.Type,
		job.Status,
		job.Attempts,
		job.MaxAttempts,
		job.ScheduledAt,
		job.CreatedAt,
		job.UpdatedAt,
	)

	return err
}

func (r *JobRepository) Claim(ctx context.Context, lease time.Duration) (*jobdomain.ProcessingJob, error) {
	const query = `
		WITH exhausted AS (
			SELECT id FROM processing_jobs
			WHERE status = '` + string(jobdomain.JobRunning) + `' AND locked_until <= NOW() AND attempts >= max_attempts
			FOR UPDATE SKIP LOCKED
		), mark_failed AS (
			UPDATE processing_jobs AS job
			SET status = '` + string(jobdomain.JobFailed) + `', last_error = '` + leaseExpiredOnFinalAttempt + `',
				finished_at = NOW(), updated_at = NOW(), locked_until = NULL, lock_token = NULL
			FROM exhausted WHERE job.id = exhausted.id
		), next_job AS (
			SELECT id FROM processing_jobs
			WHERE attempts < max_attempts AND (
				(status IN ('` + string(jobdomain.JobPending) + `', '` + string(jobdomain.JobRetrying) + `') AND scheduled_at <= NOW())
				OR (status = '` + string(jobdomain.JobRunning) + `' AND locked_until <= NOW())
			)
			ORDER BY scheduled_at, id
			LIMIT 1
			FOR UPDATE SKIP LOCKED
		)
		UPDATE processing_jobs AS job
		SET status = '` + string(jobdomain.JobRunning) + `', attempts = job.attempts + 1, started_at = NOW(),
			locked_until = NOW() + $2::bigint * interval '1 millisecond', lock_token = $1, updated_at = NOW()
		FROM next_job WHERE job.id = next_job.id
		RETURNING job.id, job.user_id, job.entry_id, job.entry_version, job.type,
			job.status, job.attempts, job.max_attempts, job.last_error, job.scheduled_at,
			job.started_at, job.finished_at, job.locked_until, job.lock_token,
			job.created_at, job.updated_at
	`
	var job jobdomain.ProcessingJob
	err := r.db.QueryRow(ctx, query, uuid.New(), lease.Milliseconds()).Scan(
		&job.ID, &job.UserID, &job.EntryID, &job.EntryVersion, &job.Type,
		&job.Status, &job.Attempts, &job.MaxAttempts, &job.LastError, &job.ScheduledAt,
		&job.StartedAt, &job.FinishedAt, &job.LockedUntil, &job.LockToken,
		&job.CreatedAt, &job.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &job, nil
}

func (r *JobRepository) Complete(ctx context.Context, jobID, lockToken uuid.UUID) error {
	return r.transition(ctx, jobID, lockToken, jobdomain.JobCompleted, nil, nil)
}

func (r *JobRepository) VerifyOwnership(ctx context.Context, job *jobdomain.ProcessingJob) error {
	const query = `
		SELECT id FROM processing_jobs
		WHERE id = $1 AND lock_token = $2 AND status = '` + string(jobdomain.JobRunning) + `'
			AND locked_until > clock_timestamp() AND user_id = $3 AND entry_id = $4 AND entry_version = $5
		FOR UPDATE
	`
	var id uuid.UUID
	if err := r.db.QueryRow(ctx, query, job.ID, job.LockToken, job.UserID, job.EntryID, job.EntryVersion).Scan(&id); err != nil {
		return fmt.Errorf("verify job ownership: %w", err)
	}
	return nil
}

func (r *JobRepository) Retry(ctx context.Context, jobID, lockToken uuid.UUID, reason string, scheduledAt time.Time) error {
	return r.transition(ctx, jobID, lockToken, jobdomain.JobRetrying, &reason, &scheduledAt)
}

func (r *JobRepository) Fail(ctx context.Context, jobID, lockToken uuid.UUID, reason string) error {
	return r.transition(ctx, jobID, lockToken, jobdomain.JobFailed, &reason, nil)
}

func (r *JobRepository) Cancel(ctx context.Context, jobID, lockToken uuid.UUID) error {
	return r.transition(ctx, jobID, lockToken, jobdomain.JobCancelled, nil, nil)
}

func (r *JobRepository) ResetFailedExtraction(ctx context.Context, userID, entryID uuid.UUID, version, maxAttempts int) (bool, error) {
	tag, err := r.db.Exec(ctx, `
		UPDATE processing_jobs
		SET status = 'pending', attempts = 0, max_attempts = $4, last_error = NULL,
			scheduled_at = statement_timestamp(), started_at = NULL, finished_at = NULL,
			updated_at = statement_timestamp(), lock_token = NULL, locked_until = NULL
		WHERE user_id = $1 AND entry_id = $2 AND entry_version = $3
			AND type = 'extract_thoughts' AND status = 'failed'
	`, userID, entryID, version, maxAttempts)
	return tag.RowsAffected() == 1, err
}

func (r *JobRepository) LockEntryJobs(ctx context.Context, userID, entryID uuid.UUID) error {
	_, err := r.db.Exec(ctx, `
		SELECT id FROM processing_jobs WHERE user_id = $1 AND entry_id = $2 ORDER BY id FOR UPDATE
	`, userID, entryID)
	return err
}

func (r *JobRepository) transition(
	ctx context.Context,
	jobID, lockToken uuid.UUID,
	status jobdomain.JobStatus,
	reason *string,
	scheduledAt *time.Time,
) error {
	const query = `
		UPDATE processing_jobs
		SET status = $3, last_error = $4, scheduled_at = COALESCE($5, scheduled_at),
			finished_at = CASE WHEN $3 = '` + string(jobdomain.JobRetrying) + `' THEN NULL ELSE NOW() END,
			updated_at = NOW(), locked_until = NULL, lock_token = NULL
		WHERE id = $1 AND lock_token = $2 AND status = '` + string(jobdomain.JobRunning) + `' AND locked_until > clock_timestamp()
			AND ($3 <> '` + string(jobdomain.JobRetrying) + `' OR attempts < max_attempts)
	`
	result, err := r.db.Exec(ctx, query, jobID, lockToken, status, reason, scheduledAt)
	if err != nil {
		return err
	}
	if result.RowsAffected() == 0 {
		return errors.New("job transition rejected: lease lost or retry limit reached")
	}
	return nil
}
