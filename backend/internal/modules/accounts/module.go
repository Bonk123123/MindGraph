package accounts

import (
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/modules/accounts/application/port"
	"MindGraph/internal/modules/accounts/application/profile"
	"MindGraph/internal/modules/accounts/application/sessions"
	"MindGraph/internal/modules/accounts/infrastructure/postgres"
)

func NewServices(pool *pgxpool.Pool, hasher port.Hasher, deleteWithin postgres.DeleteScope, lifetimes sessions.Lifetimes) (*sessions.Service, *profile.Service, error) {
	auth, err := sessions.NewService(postgres.NewAuthStore(pool), hasher, lifetimes)
	if err != nil {
		return nil, nil, err
	}
	return auth, profile.NewService(postgres.NewProfileStore(pool, deleteWithin), hasher), nil
}
