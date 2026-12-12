package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	platform "MindGraph/internal/platform/postgres"
)

type DeleteScope func(context.Context, uuid.UUID, func(platform.DBTX) error) error

type ProfileStore struct {
	*AccountRepository
	pool         *pgxpool.Pool
	deleteWithin DeleteScope
}

func NewProfileStore(pool *pgxpool.Pool, deleteWithin DeleteScope) *ProfileStore {
	return &ProfileStore{AccountRepository: NewAccountRepository(pool), pool: pool, deleteWithin: deleteWithin}
}

func (s *ProfileStore) DeleteUser(ctx context.Context, id uuid.UUID) error {
	return s.deleteWithin(ctx, id, func(db platform.DBTX) error {
		return NewAccountRepository(db).DeleteUser(ctx, id)
	})
}

func (s *ProfileStore) ReplacePassword(ctx context.Context, id uuid.UUID, oldHash, newHash string) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		if err := NewAccountRepository(tx).ReplacePasswordHash(ctx, id, oldHash, newHash); err != nil {
			return err
		}
		return NewSessionRepository(tx).RevokeUserSessions(ctx, id)
	})
}
