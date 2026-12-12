BEGIN;

CREATE UNIQUE INDEX processing_jobs_entry_version_type_key
ON processing_jobs (entry_id, entry_version, type);

CREATE INDEX idx_processing_jobs_pending
ON processing_jobs (scheduled_at, id)
WHERE status IN ('pending', 'retrying');

CREATE INDEX idx_processing_jobs_running
ON processing_jobs (locked_until)
WHERE status = 'running';

COMMIT;
