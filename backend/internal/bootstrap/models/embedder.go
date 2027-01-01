package models

import (
	"context"
	"errors"
	"time"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/modules/thinking/application/semantics"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
	"MindGraph/internal/modules/thinking/infrastructure/gemini"
	"MindGraph/internal/modules/thinking/infrastructure/ollama"
	"MindGraph/internal/modules/thinking/infrastructure/openai"
	platformgemini "MindGraph/internal/platform/gemini"
	platformopenai "MindGraph/internal/platform/openai"
	"MindGraph/internal/platform/postgres"
)

func NewEmbedder(cfg config.Analysis) (semantics.Embedder, error) {
	if cfg.Provider == config.ProviderGemini {
		client, err := platformgemini.NewClient(config.GeminiAPIKey())
		if err != nil {
			return nil, err
		}
		return gemini.NewEmbedder(client, cfg.GeminiEmbeddingModel), nil
	}
	if cfg.Provider == config.ProviderOllama {
		return ollama.NewEmbedder(cfg.OllamaBaseURL, cfg.OllamaEmbeddingModel)
	}
	if cfg.Provider != config.ProviderOpenAI {
		return nil, errors.New("unknown analysis provider")
	}
	key := config.OpenAIAPIKey()
	if key == "" {
		return nil, errors.New("OPENAI_API_KEY is required for OpenAI embeddings")
	}
	return openai.NewEmbedder(platformopenai.NewClient(key), cfg.OpenAIEmbeddingModel), nil
}

func QueryEmbedding(db postgres.DBTX) semantics.QueryEmbedding {
	return func(ctx context.Context, query string) (entity.Embedding, error) {
		cfg, err := config.LoadRuntime(ctx, db)
		if err != nil {
			return entity.Embedding{}, err
		}
		embedder, err := NewEmbedder(cfg.Analysis)
		if err != nil {
			return entity.Embedding{}, err
		}
		embedCtx, cancel := context.WithTimeout(ctx, time.Duration(cfg.Worker.JobTimeoutMS)*time.Millisecond)
		defer cancel()
		var vectors [][]float32
		var model string
		if geminiEmbedder, ok := embedder.(*gemini.Embedder); ok {
			vectors, model, err = geminiEmbedder.EmbedQuery(embedCtx, query)
		} else {
			vectors, model, err = embedder.Embed(embedCtx, []string{query})
		}
		if err != nil {
			return entity.Embedding{}, err
		}
		if len(vectors) != 1 {
			return entity.Embedding{}, errors.New("embedding response has an invalid vector count")
		}
		return entity.NewEmbedding(model, vectors[0])
	}
}
