BEGIN;

-- Existing relations have no recorded provenance. Preserve them on text edits.
ALTER TABLE relations ADD COLUMN generated boolean NOT NULL DEFAULT false;

COMMIT;
