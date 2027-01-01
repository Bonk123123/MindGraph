package config

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/url"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5"

	"MindGraph/internal/platform/postgres"
)

type Runtime struct {
	Version         int64      `json:"-"`
	RejectedVersion int64      `json:"-"`
	Rejection       error      `json:"-"`
	Graph           Graph      `json:"graph"`
	Clustering      Clustering `json:"clustering"`
	Relations       Relations  `json:"relations"`
	Worker          Worker     `json:"worker"`
	Analysis        Analysis   `json:"analysis"`
	Sessions        Sessions   `json:"sessions"`
}

type Graph struct {
	NodeSpacing    float64  `json:"node_spacing"`
	GroupGap       *float64 `json:"group_gap"`
	RowWidth       float64  `json:"row_width"`
	PositionJitter float64  `json:"position_jitter"`
}

type Clustering struct {
	MinClusterSimilarity   *float64 `json:"min_cluster_similarity"`
	MinCandidateSimilarity *float64 `json:"min_candidate_similarity"`
	MinThoughts            int      `json:"min_thoughts"`
}

type Relations struct {
	MinSimilarity *float64 `json:"min_similarity"`
	MaxPerThought int      `json:"max_per_thought"`
}

type Worker struct {
	Concurrency      int `json:"concurrency"`
	PollIntervalMS   int `json:"poll_interval_ms"`
	JobTimeoutMS     int `json:"job_timeout_ms"`
	FailureTimeoutMS int `json:"failure_timeout_ms"`
	LeaseMS          int `json:"lease_ms"`
	MaxAttempts      int `json:"max_attempts"`
	RetryBaseMS      int `json:"retry_base_ms"`
	RetryMaxMS       int `json:"retry_max_ms"`
}

type Analysis struct {
	Provider             string   `json:"provider"`
	GeminiModel          string   `json:"gemini_model"`
	GeminiEmbeddingModel string   `json:"gemini_embedding_model"`
	OllamaBaseURL        string   `json:"ollama_base_url"`
	OllamaModel          string   `json:"ollama_model"`
	OllamaEmbeddingModel string   `json:"ollama_embedding_model"`
	OpenAIModel          string   `json:"openai_model"`
	OpenAIEmbeddingModel string   `json:"openai_embedding_model"`
	MaxThoughts          int      `json:"max_thoughts"`
	ExtractionMaxTokens  int64    `json:"extraction_max_tokens"`
	ClusterMaxTokens     int64    `json:"cluster_max_tokens"`
	OllamaTemperature    *float64 `json:"ollama_temperature"`
	OllamaThink          *bool    `json:"ollama_think"`
}

type Sessions struct {
	AccessTTLSeconds  int `json:"access_ttl_seconds"`
	RefreshTTLSeconds int `json:"refresh_ttl_seconds"`
}

// LoadRuntime reads a single committed configuration version for the caller's operation.
func LoadRuntime(ctx context.Context, db postgres.DBTX) (Runtime, error) {
	var rejectedVersion int64
	var rejection error
	for ceiling := int64(math.MaxInt64); ; {
		var version int64
		var raw []byte
		err := db.QueryRow(ctx, `
			SELECT version, config FROM runtime_configs WHERE version <= $1
			ORDER BY version DESC LIMIT 1
		`, ceiling).Scan(&version, &raw)
		if errors.Is(err, pgx.ErrNoRows) && rejection != nil {
			return Runtime{}, rejection
		}
		if err != nil {
			return Runtime{}, fmt.Errorf("read runtime config: %w", err)
		}
		cfg, err := decodeRuntime(version, raw)
		if err == nil {
			cfg.RejectedVersion, cfg.Rejection = rejectedVersion, rejection
			return cfg, nil
		}
		if rejection == nil {
			rejectedVersion, rejection = version, err
		}
		ceiling = version - 1
	}
}

func decodeRuntime(version int64, raw []byte) (Runtime, error) {
	var cfg Runtime
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&cfg); err != nil {
		return Runtime{}, fmt.Errorf("decode runtime config version %d: %w", version, err)
	}
	cfg.Version = version
	if err := cfg.validate(); err != nil {
		return Runtime{}, fmt.Errorf("runtime config version %d: %w", version, err)
	}
	return cfg, nil
}

func (c Runtime) validate() error {
	if c.Graph.NodeSpacing <= 0 || c.Graph.GroupGap == nil || *c.Graph.GroupGap < 0 || c.Graph.RowWidth <= 0 ||
		c.Graph.NodeSpacing > 1e6 || *c.Graph.GroupGap > 1e6 || c.Graph.RowWidth > 1e6 {
		return fmt.Errorf("invalid graph distances")
	}
	if c.Graph.PositionJitter < 0 || c.Graph.PositionJitter > 0.25 {
		return fmt.Errorf("graph.position_jitter must be between 0 and 0.25")
	}
	if !similarity(c.Clustering.MinClusterSimilarity) || !similarity(c.Clustering.MinCandidateSimilarity) ||
		c.Clustering.MinThoughts < 2 || !similarity(c.Relations.MinSimilarity) || c.Relations.MaxPerThought < 1 {
		return fmt.Errorf("invalid clustering or relation parameters")
	}
	w := c.Worker
	if w.Concurrency < 1 || w.Concurrency > 100 || w.PollIntervalMS < 10 || w.PollIntervalMS > 60000 ||
		w.JobTimeoutMS < 1 || w.FailureTimeoutMS < 1 || w.LeaseMS > 86400000 ||
		w.JobTimeoutMS >= w.LeaseMS || w.FailureTimeoutMS >= w.LeaseMS-w.JobTimeoutMS ||
		w.MaxAttempts < 1 || w.RetryBaseMS < 1 || w.RetryMaxMS < w.RetryBaseMS || w.RetryMaxMS > 86400000 {
		return fmt.Errorf("invalid worker parameters")
	}
	a := c.Analysis
	if a.MaxThoughts < 1 || a.ExtractionMaxTokens < 1 || a.ClusterMaxTokens < 1 || !a.validProvider() {
		return fmt.Errorf("invalid analysis parameters")
	}
	if c.Sessions.AccessTTLSeconds < 1 || c.Sessions.RefreshTTLSeconds < c.Sessions.AccessTTLSeconds ||
		c.Sessions.RefreshTTLSeconds > 31536000 {
		return fmt.Errorf("invalid session lifetimes")
	}
	return nil
}

var geminiModelID = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9._-]*$`)

func (a Analysis) validProvider() bool {
	switch a.Provider {
	case ProviderGemini:
		return geminiModelID.MatchString(a.GeminiModel) && geminiModelID.MatchString(a.GeminiEmbeddingModel)
	case ProviderOpenAI:
		return strings.TrimSpace(a.OpenAIModel) != "" && strings.TrimSpace(a.OpenAIEmbeddingModel) != ""
	case ProviderOllama:
		endpoint, err := url.Parse(a.OllamaBaseURL)
		return err == nil && (endpoint.Scheme == "http" || endpoint.Scheme == "https") && endpoint.Hostname() != "" &&
			endpoint.User == nil && endpoint.RawQuery == "" && endpoint.Fragment == "" &&
			strings.TrimSpace(a.OllamaModel) != "" && strings.TrimSpace(a.OllamaEmbeddingModel) != "" &&
			a.OllamaTemperature != nil && *a.OllamaTemperature >= 0 && *a.OllamaTemperature <= 2 && a.OllamaThink != nil
	default:
		return false
	}
}

func similarity(value *float64) bool {
	return value != nil && *value >= -1 && *value <= 1
}
