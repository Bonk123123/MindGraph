package api

import (
	"context"
	"errors"
	"log"
	"log/slog"
	"net"
	"net/http"

	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/bootstrap/worker"
	"MindGraph/internal/platform/postgres"
)

func Run(ctx context.Context) error {
	cfg := config.LoadAPI()
	if cfg.RunWorker && cfg.DatabaseURL == "" {
		return errors.New("DATABASE_URL is required when RUN_WORKER=true")
	}
	var db *pgxpool.Pool
	if cfg.DatabaseURL != "" {
		connectCtx, cancel := context.WithTimeout(ctx, config.DatabaseConnectTimeout)
		var err error
		db, err = postgres.Open(connectCtx, cfg.DatabaseURL)
		cancel()
		if err != nil {
			return err
		}
		defer db.Close()
		log.Print("PostgreSQL and pgvector are available")
	}

	handler, err := NewAPIHandler(db)
	if err != nil {
		return err
	}
	server := &http.Server{
		Addr:              cfg.Addr,
		Handler:           handler,
		ReadHeaderTimeout: config.HTTPReadHeaderTimeout,
	}
	listener, err := (&net.ListenConfig{}).Listen(ctx, "tcp", server.Addr)
	if err != nil {
		return err
	}
	log.Printf("MindGraph API listening on http://%s", listener.Addr())
	if cfg.RunWorker {
		workerCtx, stopWorker := context.WithCancel(ctx)
		workerDone := make(chan struct{})
		go func() {
			defer close(workerDone)
			worker.RunQueue(workerCtx, db, slog.Default())
		}()
		defer func() {
			stopWorker()
			<-workerDone
		}()
	}
	done := make(chan error, 1)
	go func() { done <- server.Serve(listener) }()

	select {
	case err := <-done:
		return err
	case <-ctx.Done():
		shutdownCtx, cancel := context.WithTimeout(context.Background(), config.HTTPShutdownTimeout)
		defer cancel()
		if err := server.Shutdown(shutdownCtx); err != nil {
			return errors.Join(err, server.Close())
		}
		if err := <-done; !errors.Is(err, http.ErrServerClosed) {
			return err
		}
		return nil
	}
}
