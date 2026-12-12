BEGIN;

CREATE TABLE runtime_configs (
    version bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    config jsonb NOT NULL CHECK (jsonb_typeof(config) = 'object'),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

INSERT INTO runtime_configs (config) VALUES ($config$
{
    "graph": {"node_spacing": 180, "group_gap": 180, "row_width": 1800},
    "clustering": {"min_cluster_similarity": 0.75, "min_candidate_similarity": 0.70, "min_thoughts": 3},
    "relations": {"min_similarity": 0.75, "max_per_thought": 12},
    "worker": {
        "concurrency": 5, "poll_interval_ms": 1000, "job_timeout_ms": 90000,
        "failure_timeout_ms": 5000, "lease_ms": 120000, "max_attempts": 5,
        "retry_base_ms": 1000, "retry_max_ms": 64000
    },
    "analysis": {
        "provider": "ollama", "ollama_base_url": "http://127.0.0.1:11434",
        "ollama_model": "qwen3.5:4b", "ollama_embedding_model": "bge-m3",
        "openai_model": "gpt-5-mini", "openai_embedding_model": "text-embedding-3-small",
        "max_thoughts": 50, "extraction_max_tokens": 8192, "cluster_max_tokens": 8192,
        "ollama_temperature": 0, "ollama_think": false
    },
    "sessions": {"access_ttl_seconds": 900, "refresh_ttl_seconds": 2592000}
}
$config$);

COMMIT;
