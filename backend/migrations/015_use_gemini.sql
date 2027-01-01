BEGIN;

INSERT INTO runtime_configs (config)
SELECT jsonb_set(config, '{analysis}', (config->'analysis') || jsonb_build_object(
    'provider', 'gemini',
    'gemini_model', 'gemini-3.5-flash-lite',
    'gemini_embedding_model', 'gemini-embedding-2'
))
FROM (
    SELECT config FROM runtime_configs
    WHERE jsonb_typeof(config->'analysis') = 'object'
    ORDER BY version DESC LIMIT 1
) AS latest
WHERE config->'analysis'->>'provider' = 'ollama';

COMMIT;
