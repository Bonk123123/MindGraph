BEGIN;

CREATE TABLE entries (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL,
    content text NOT NULL CHECK (char_length(content) BETWEEN 1 AND 20000),
    status text NOT NULL CHECK (status IN ('pending', 'processing', 'processed', 'failed', 'outdated')),
    version integer NOT NULL CHECK (version > 0),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    UNIQUE (user_id, id)
);

CREATE TABLE processing_jobs (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL,
    entry_id uuid NOT NULL,
    entry_version integer NOT NULL CHECK (entry_version > 0),
    type text NOT NULL,
    status text NOT NULL,
    attempts integer NOT NULL CHECK (attempts >= 0),
    max_attempts integer NOT NULL CHECK (max_attempts > 0),
    last_error text,
    scheduled_at timestamptz NOT NULL,
    started_at timestamptz,
    finished_at timestamptz,
    locked_until timestamptz,
    lock_token uuid,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    FOREIGN KEY (user_id, entry_id) REFERENCES entries (user_id, id) ON DELETE CASCADE
);

COMMIT;
