BEGIN;

CREATE FUNCTION entry_status_for_extraction(job_status text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT CASE job_status
        WHEN 'pending' THEN 'pending'
        WHEN 'retrying' THEN 'pending'
        WHEN 'running' THEN 'processing'
        WHEN 'completed' THEN 'processed'
        WHEN 'failed' THEN 'failed'
    END;
$$;

CREATE FUNCTION sync_entry_processing_status() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    entry_status text := entry_status_for_extraction(NEW.status);
BEGIN
    IF entry_status IS NOT NULL THEN
        UPDATE entries AS entry
        SET status = entry_status, updated_at = GREATEST(entry.updated_at, NEW.updated_at)
        WHERE entry.id = NEW.entry_id AND entry.user_id = NEW.user_id
            AND entry.version = NEW.entry_version;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER extraction_job_sync_entry_status
AFTER UPDATE OF status ON processing_jobs
FOR EACH ROW WHEN (NEW.type = 'extract_thoughts')
EXECUTE FUNCTION sync_entry_processing_status();

UPDATE entries AS entry
SET status = entry_status_for_extraction(job.status),
    updated_at = GREATEST(entry.updated_at, job.updated_at)
FROM processing_jobs AS job
WHERE entry.id = job.entry_id AND entry.user_id = job.user_id
    AND entry.version = job.entry_version AND job.type = 'extract_thoughts'
    AND entry_status_for_extraction(job.status) IS NOT NULL;

COMMIT;
