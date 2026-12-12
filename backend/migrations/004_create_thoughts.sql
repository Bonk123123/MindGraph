BEGIN;

CREATE TABLE thoughts (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL,
    entry_id uuid NOT NULL,
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 200),
    content text NOT NULL CHECK (char_length(content) BETWEEN 1 AND 20000),
    type text NOT NULL CHECK (type IN ('observation', 'belief', 'question', 'hypothesis', 'emotion', 'idea', 'intention')),
    origin text NOT NULL CHECK (origin IN ('ai', 'manual')),
    review_status text NOT NULL CHECK (review_status IN ('pending', 'accepted', 'rejected')),
    source_start integer NOT NULL CHECK (source_start >= 0),
    source_end integer NOT NULL CHECK (source_end > source_start),
    entry_version integer NOT NULL CHECK (entry_version > 0),
    importance double precision NOT NULL CHECK (importance BETWEEN 0 AND 1),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    FOREIGN KEY (user_id, entry_id) REFERENCES entries (user_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_thoughts_entry_version ON thoughts (user_id, entry_id, entry_version);

COMMIT;
