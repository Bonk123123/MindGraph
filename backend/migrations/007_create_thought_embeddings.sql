BEGIN;

CREATE TABLE thought_embeddings (
    thought_id uuid PRIMARY KEY REFERENCES thoughts(id) ON DELETE CASCADE,
    model text NOT NULL CHECK (model <> ''),
    embedding vector NOT NULL,
    created_at timestamptz NOT NULL
);

COMMIT;
