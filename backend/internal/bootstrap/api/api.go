package api

import (
	"context"
	"errors"
	"log"
	"net"
	"net/http"

	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/platform/postgres"
)

func Run(ctx context.Context) error {
	cfg := config.LoadAPI()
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
