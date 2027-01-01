package worker

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/bootstrap/models"
	apppostgres "MindGraph/internal/bootstrap/postgres"
	"MindGraph/internal/modules/clustering"
	"MindGraph/internal/modules/journal"
	"MindGraph/internal/modules/thinking/application/command"
	"MindGraph/internal/modules/thinking/application/port"
	semantic "MindGraph/internal/modules/thinking/application/semantics"
	"MindGraph/internal/modules/thinking/application/service"
	processingworker "MindGraph/internal/modules/thinking/delivery/jobs"
	jobdomain "MindGraph/internal/modules/thinking/domain/job"
	"MindGraph/internal/modules/thinking/infrastructure/extraction"
	processingpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
	platformgemini "MindGraph/internal/platform/gemini"
	"MindGraph/internal/platform/model"
	platformollama "MindGraph/internal/platform/ollama"
	platformopenai "MindGraph/internal/platform/openai"
	"MindGraph/internal/platform/postgres"
)

func Run(ctx context.Context) error {
	dsn := config.DatabaseURL()
	if dsn == "" {
		return errors.New("DATABASE_URL is required")
	}

	connectCtx, cancel := context.WithTimeout(ctx, config.DatabaseConnectTimeout)
	db, err := postgres.Open(connectCtx, dsn)
	cancel()
	if err != nil {
		return err
	}
	defer db.Close()

	RunQueue(ctx, db, slog.Default())
	return nil
}

// RunQueue uses the caller's pool and waits for active jobs before returning.
func RunQueue(ctx context.Context, db *pgxpool.Pool, logger *slog.Logger) {
	jobs := processingpostgres.NewJobRepository(db)
	var active atomic.Int32
	var pending sync.WaitGroup
	defer pending.Wait()
	finished := make(chan struct{}, 1)

	var executor *processingworker.Worker
	var version int64
	var warnedVersion int64
	pollInterval := time.Second
	for ctx.Err() == nil {
		cfg, err := config.LoadRuntime(ctx, db)
		if err == nil && cfg.RejectedVersion != warnedVersion {
			if cfg.Rejection != nil {
				logger.Warn("invalid runtime config ignored", "active_version", cfg.Version, "error", cfg.Rejection)
			}
			warnedVersion = cfg.RejectedVersion
		}
		if err == nil && cfg.Version != version {
			executor, err = newWorker(db, jobs, cfg, logger)
			if err == nil {
				version = cfg.Version
				logger.Info("worker config loaded", "version", version, "concurrency", cfg.Worker.Concurrency, "provider", cfg.Analysis.Provider)
			}
		}
		if err != nil && ctx.Err() == nil {
			logger.Error("failed to load worker config", "error", err)
		}
		if err == nil {
			pollInterval = time.Duration(cfg.Worker.PollIntervalMS) * time.Millisecond
			lease := time.Duration(cfg.Worker.LeaseMS) * time.Millisecond
			for ctx.Err() == nil && int(active.Load()) < cfg.Worker.Concurrency {
				job, err := jobs.Claim(ctx, lease)
				if err != nil && ctx.Err() == nil {
					logger.Error("failed to claim job", "error", err)
				}
				if job == nil {
					break
				}
				active.Add(1)
				executorForJob := executor
				pending.Go(func() {
					executorForJob.Execute(ctx, job)
					active.Add(-1)
					select {
					case finished <- struct{}{}:
					default:
					}
				})
			}
		}
		timer := time.NewTimer(pollInterval)
		select {
		case <-ctx.Done():
		case <-finished:
		case <-timer.C:
		}
		timer.Stop()
	}
}

func newWorker(db *pgxpool.Pool, jobs *processingpostgres.JobRepository, cfg config.Runtime, logger *slog.Logger) (*processingworker.Worker, error) {
	analyzer, clusterAnalyzer, embedder, err := newThoughtServices(cfg.Analysis)
	if err != nil {
		return nil, err
	}
	extractThoughts := command.NewExtractThoughtsHandler(
		journal.NewSources(db),
		analyzer,
		semantic.NewThoughtEmbedder(embedder),
		service.NewExtraction(apppostgres.NewExtractionTransactions(db).WithConfig(cfg), clusterAnalyzer),
		cfg.Analysis.MaxThoughts,
	)
	processor := service.NewJobProcessor(map[jobdomain.JobType]port.JobHandler{
		jobdomain.JobExtractThoughts: extractThoughts,
	}, jobs, time.Duration(cfg.Worker.RetryBaseMS)*time.Millisecond, time.Duration(cfg.Worker.RetryMaxMS)*time.Millisecond)
	return processingworker.NewWorker(processor, logger, time.Duration(cfg.Worker.JobTimeoutMS)*time.Millisecond,
		time.Duration(cfg.Worker.FailureTimeoutMS)*time.Millisecond), nil
}

func newThoughtServices(cfg config.Analysis) (port.ThoughtAnalyzer, service.ClusterAnalyzer, semantic.Embedder, error) {
	embedder, err := models.NewEmbedder(cfg)
	if err != nil {
		return nil, nil, nil, err
	}
	var generator model.JSONGenerator
	prompt := extraction.StructuredPrompt()
	switch cfg.Provider {
	case config.ProviderGemini:
		client, err := platformgemini.NewClient(config.GeminiAPIKey())
		if err != nil {
			return nil, nil, nil, err
		}
		generator = platformgemini.NewJSONGenerator(client, cfg.GeminiModel)
	case config.ProviderOpenAI:
		generator = platformopenai.NewJSONGenerator(platformopenai.NewClient(config.OpenAIAPIKey()), cfg.OpenAIModel)
	case config.ProviderOllama:
		prompt = extraction.OllamaPrompt()
		generator, err = platformollama.NewJSONGenerator(cfg.OllamaBaseURL, cfg.OllamaModel, platformollama.GenerationSettings{
			Temperature: *cfg.OllamaTemperature,
			Think:       *cfg.OllamaThink,
		})
		if err != nil {
			return nil, nil, nil, err
		}
	default:
		return nil, nil, nil, errors.New("unknown analysis provider")
	}
	return extraction.NewThoughtAnalyzer(generator, prompt, cfg.MaxThoughts, cfg.ExtractionMaxTokens),
		clustering.NewAnalyzer(generator, cfg.ClusterMaxTokens), embedder, nil
}
