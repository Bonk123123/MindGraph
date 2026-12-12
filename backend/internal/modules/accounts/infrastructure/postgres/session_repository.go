package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	application "MindGraph/internal/modules/accounts/application/sessions"
	"MindGraph/internal/modules/accounts/domain/entity"
	platform "MindGraph/internal/platform/postgres"
)

type SessionRepository struct{ db platform.DBTX }

func NewSessionRepository(db platform.DBTX) *SessionRepository { return &SessionRepository{db: db} }

func (r *SessionRepository) SaveSession(ctx context.Context, userID uuid.UUID, s entity.Session) error {
	_, err := r.db.Exec(ctx, `INSERT INTO auth_sessions
  (user_id,access_hash,refresh_hash,access_expires_at,refresh_expires_at)
  VALUES ($1,$2,$3,$4,$5)`,
		userID, s.AccessHash[:], s.RefreshHash[:], s.AccessExpiresAt, s.RefreshExpiresAt)
	return err
}

func (r *SessionRepository) Rotate(ctx context.Context, old entity.TokenHash, s entity.Session) error {
	result, err := r.db.Exec(ctx, `UPDATE auth_sessions SET access_hash=$2,refresh_hash=$3,
  access_expires_at=$4,refresh_expires_at=$5 WHERE refresh_hash=$1 AND refresh_expires_at>now()`,
		old[:], s.AccessHash[:], s.RefreshHash[:], s.AccessExpiresAt, s.RefreshExpiresAt)
	if err == nil && result.RowsAffected() == 0 {
		return application.ErrUnauthorized
	}
	return err
}

func (r *SessionRepository) Revoke(ctx context.Context, hash entity.TokenHash) error {
	_, err := r.db.Exec(ctx, `DELETE FROM auth_sessions WHERE refresh_hash=$1`, hash[:])
	return err
}

func (r *SessionRepository) RevokeUserSessions(ctx context.Context, userID uuid.UUID) error {
	_, err := r.db.Exec(ctx, `DELETE FROM auth_sessions WHERE user_id=$1`, userID)
	return err
}

func (r *SessionRepository) Authenticate(ctx context.Context, hash entity.TokenHash) (uuid.UUID, error) {
	var id uuid.UUID
	err := r.db.QueryRow(ctx, `SELECT user_id FROM auth_sessions WHERE access_hash=$1 AND access_expires_at>now()`, hash[:]).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		err = application.ErrUnauthorized
	}
	return id, err
}
