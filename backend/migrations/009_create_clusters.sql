BEGIN;

CREATE TABLE clusters (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    model text NOT NULL CHECK (model <> ''),
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 200),
    description text NOT NULL CHECK (char_length(description) BETWEEN 1 AND 2000),
    centroid vector NOT NULL,
    importance double precision NOT NULL DEFAULT 0.5 CHECK (importance BETWEEN 0 AND 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (user_id, id)
);

CREATE TABLE cluster_memberships (
    user_id uuid NOT NULL,
    cluster_id uuid NOT NULL,
    thought_id uuid PRIMARY KEY REFERENCES thought_embeddings(thought_id) ON DELETE CASCADE,
    relevance double precision NOT NULL CHECK (relevance BETWEEN -1 AND 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (user_id, cluster_id) REFERENCES clusters (user_id, id) ON DELETE CASCADE,
    FOREIGN KEY (user_id, thought_id) REFERENCES thoughts (user_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_cluster_memberships_cluster ON cluster_memberships (user_id, cluster_id);

CREATE FUNCTION refresh_cluster_centroid(target_id uuid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    owner_id uuid;
    new_centroid vector;
BEGIN
    SELECT user_id INTO owner_id FROM clusters WHERE id = target_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT avg(e.embedding) INTO new_centroid
    FROM cluster_memberships m
    JOIN thought_embeddings e ON e.thought_id = m.thought_id
    WHERE m.user_id = owner_id AND m.cluster_id = target_id;

    IF new_centroid IS NULL THEN
        DELETE FROM clusters WHERE id = target_id;
    ELSE
        UPDATE clusters SET centroid = new_centroid, updated_at = clock_timestamp() WHERE id = target_id;
    END IF;
END;
$$;

CREATE FUNCTION refresh_cluster_after_member_removal() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM refresh_cluster_centroid(OLD.cluster_id);
    RETURN NULL;
END;
$$;

CREATE TRIGGER cluster_member_removed
AFTER DELETE ON cluster_memberships
FOR EACH ROW EXECUTE FUNCTION refresh_cluster_after_member_removal();

COMMIT;
