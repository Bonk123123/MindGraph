BEGIN;

CREATE TABLE graph_snapshots (
    user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    graph jsonb NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

COMMIT;
