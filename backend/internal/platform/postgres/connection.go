package postgres

import (
	"context"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
)

func Open(ctx context.Context, dsn string) (*pgxpool.Pool, error) {
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		return nil, fmt.Errorf("configure PostgreSQL: %w", err)
	}

	// Verify both the connection and pgvector's cosine distance operator.
	var distance float64
	err = pool.QueryRow(ctx, "SELECT '[1,0]'::vector <=> '[1,0]'::vector").Scan(&distance)
	if err != nil {
		pool.Close()
		return nil, fmt.Errorf("check PostgreSQL and pgvector: %w", err)
	}

	return pool, nil
}
