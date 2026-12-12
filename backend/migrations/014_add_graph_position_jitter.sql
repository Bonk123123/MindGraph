BEGIN;

INSERT INTO runtime_configs (config)
SELECT jsonb_set(config, '{graph,position_jitter}', '0.12'::jsonb)
FROM (SELECT config FROM runtime_configs ORDER BY version DESC LIMIT 1) AS latest
WHERE jsonb_typeof(config->'graph') = 'object'
    AND NOT (config->'graph' ? 'position_jitter');

COMMIT;
