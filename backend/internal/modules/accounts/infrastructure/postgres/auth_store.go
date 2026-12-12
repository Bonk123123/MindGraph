package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	user "MindGraph/internal/modules/accounts/application/profile"
	auth "MindGraph/internal/modules/accounts/application/sessions"
	"MindGraph/internal/modules/accounts/domain/entity"
)

type AuthStore struct {
	*SessionRepository
	pool *pgxpool.Pool
}

func NewAuthStore(pool *pgxpool.Pool) *AuthStore {
	return &AuthStore{SessionRepository: NewSessionRepository(pool), pool: pool}
}

func (s *AuthStore) Register(ctx context.Context, userAccount entity.User, session entity.Session) error {
	err := pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		if err := NewAccountRepository(tx).CreateUser(ctx, userAccount); err != nil {
			return err
		}
		return NewSessionRepository(tx).SaveSession(ctx, userAccount.ID, session)
	})
	if errors.Is(err, user.ErrEmailTaken) {
		return auth.ErrEmailTaken
	}
	return err
}

func (s *AuthStore) UserByEmail(ctx context.Context, email string) (entity.User, error) {
	account, err := NewAccountRepository(s.pool).CredentialsByEmail(ctx, email)
	if errors.Is(err, user.ErrNotFound) {
		err = auth.ErrUnauthorized
	}
	return account, err
}

func (s *AuthStore) CreateSession(ctx context.Context, id uuid.UUID, email, passwordHash string, session entity.Session) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		err := NewAccountRepository(tx).LockCredentials(ctx, id, email, passwordHash)
		if errors.Is(err, user.ErrNotFound) {
			return auth.ErrUnauthorized
		}
		if err != nil {
			return err
		}
		return NewSessionRepository(tx).SaveSession(ctx, id, session)
	})
}
