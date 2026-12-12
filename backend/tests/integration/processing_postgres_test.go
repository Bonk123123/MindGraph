package integration

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	journal "MindGraph/internal/modules/journal/domain/entity"
	journalpostgres "MindGraph/internal/modules/journal/infrastructure/postgres"
	"MindGraph/internal/modules/thinking/application/service"
	jobdomain "MindGraph/internal/modules/thinking/domain/job"
	processingpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
)

func TestExtractionFailurePostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	ctx := t.Context()
	conn, err := pgx.Connect(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(context.Background())
	tx, err := conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())

	userID := uuid.New()
	if _, err := tx.Exec(ctx, "INSERT INTO users VALUES ($1,'Test',$2,'fixture',now(),now())", userID, userID.String()+"@example.test"); err != nil {
		t.Fatal(err)
	}
	entry, err := journal.NewEntry(userID, "note")
	if err != nil {
		t.Fatal(err)
	}
	entries := journalpostgres.NewEntryRepository(tx)
	if err := entries.Create(ctx, entry); err != nil {
		t.Fatal(err)
	}
	jobs := processingpostgres.NewJobRepository(tx)
	job := jobdomain.NewExtractThoughtsJob(userID, entry.ID, entry.Version)
	if err := jobs.Create(ctx, job); err != nil {
		t.Fatal(err)
	}
	processor := service.NewJobProcessor(nil, jobs, time.Second, 64*time.Second)
	cause := errors.New("provider timeout")

	for _, step := range []struct {
		attempt     int
		jobStatus   jobdomain.JobStatus
		entryStatus journal.EntryStatus
	}{
		{1, jobdomain.JobRetrying, journal.EntryPending},
		{job.MaxAttempts, jobdomain.JobFailed, journal.EntryFailed},
	} {
		token := uuid.New()
		job.LockToken = &token
		job.Attempts = step.attempt
		if _, err := tx.Exec(ctx, `
			UPDATE processing_jobs SET status = 'running', attempts = $2,
				lock_token = $3, locked_until = clock_timestamp() + interval '2 minutes'
			WHERE id = $1
		`, job.ID, step.attempt, token); err != nil {
			t.Fatal(err)
		}
		if err := processor.RecordFailure(ctx, job, cause); err != nil {
			t.Fatal(err)
		}
		var status jobdomain.JobStatus
		var scheduled time.Time
		var reason string
		var released bool
		err := tx.QueryRow(ctx, `
			SELECT status, scheduled_at, last_error, lock_token IS NULL AND locked_until IS NULL
			FROM processing_jobs WHERE id = $1
		`, job.ID).Scan(&status, &scheduled, &reason, &released)
		if err != nil || status != step.jobStatus || reason != cause.Error() || !released {
			t.Fatalf("job = %s, error = %q, released = %v, query error = %v", status, reason, released, err)
		}
		if status == jobdomain.JobRetrying && !scheduled.After(job.ScheduledAt) {
			t.Fatal("retry did not move the scheduled time")
		}
		got, err := entries.GetByID(ctx, userID, entry.ID)
		if err != nil || got.Status != step.entryStatus {
			t.Fatalf("entry = %+v, error = %v", got, err)
		}
		var storedStatus journal.EntryStatus
		err = tx.QueryRow(ctx, "SELECT status FROM entries WHERE id = $1", entry.ID).Scan(&storedStatus)
		if err != nil || storedStatus != step.entryStatus {
			t.Fatalf("stored entry status = %q, want %q, error = %v", storedStatus, step.entryStatus, err)
		}
	}
}

func TestClaimRecoversLeasePostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	ctx := t.Context()
	conn, err := pgx.Connect(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(context.Background())
	tx, err := conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())
	if _, err := tx.Exec(ctx, "CREATE TEMP TABLE processing_jobs (LIKE public.processing_jobs INCLUDING ALL) ON COMMIT DROP"); err != nil {
		t.Fatal(err)
	}
	jobs := processingpostgres.NewJobRepository(tx)
	value := jobdomain.NewExtractThoughtsJob(uuid.New(), uuid.New(), 1)
	value.ScheduledAt = time.Now().Add(-time.Minute)
	if err := jobs.Create(ctx, value); err != nil {
		t.Fatal(err)
	}

	first, err := jobs.Claim(ctx, 2*time.Minute)
	if err != nil || first == nil || first.ID != value.ID || first.LockToken == nil || first.Attempts != 1 {
		t.Fatalf("first claim = %+v, error %v", first, err)
	}
	expire := func(attempts int) {
		t.Helper()
		const statement = "UPDATE processing_jobs SET attempts = $2, locked_until = now() - interval '1 second' WHERE id = $1"
		if _, err := tx.Exec(ctx, statement, value.ID, attempts); err != nil {
			t.Fatal(err)
		}
	}
	expire(first.Attempts)
	next, err := jobs.Claim(ctx, 2*time.Minute)
	if err != nil || next == nil || next.ID != value.ID || next.LockToken == nil || *next.LockToken == *first.LockToken || next.Attempts != 2 {
		t.Fatalf("recovered claim = %+v, error %v", next, err)
	}
	if err := jobs.Complete(ctx, first.ID, *first.LockToken); err == nil {
		t.Fatal("previous lease completed the job")
	}
	if err := jobs.VerifyOwnership(ctx, next); err != nil {
		t.Fatal(err)
	}

	expire(value.MaxAttempts)
	exhausted, err := jobs.Claim(ctx, 2*time.Minute)
	if err != nil || exhausted != nil {
		t.Fatalf("claim after final expiry = %+v, error %v", exhausted, err)
	}
	var status jobdomain.JobStatus
	var released bool
	err = tx.QueryRow(ctx, "SELECT status, locked_until IS NULL AND lock_token IS NULL FROM processing_jobs WHERE id = $1", value.ID).Scan(&status, &released)
	if err != nil || status != jobdomain.JobFailed || !released {
		t.Fatalf("exhausted job status %s, released %t, error %v", status, released, err)
	}
}
