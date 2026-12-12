BEGIN;

ALTER TABLE thoughts ADD CONSTRAINT thoughts_user_id_id_key UNIQUE (user_id, id);

CREATE TABLE relations (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL,
    source_id uuid NOT NULL,
    target_id uuid NOT NULL,
    similarity double precision NOT NULL CHECK (similarity BETWEEN -1 AND 1),
    created_at timestamptz NOT NULL,
    CHECK (source_id < target_id),
    UNIQUE (user_id, source_id, target_id),
    FOREIGN KEY (user_id, source_id) REFERENCES thoughts (user_id, id) ON DELETE CASCADE,
    FOREIGN KEY (user_id, target_id) REFERENCES thoughts (user_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_relations_target ON relations (user_id, target_id);

COMMIT;
