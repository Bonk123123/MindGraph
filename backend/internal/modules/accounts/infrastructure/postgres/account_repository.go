package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	application "MindGraph/internal/modules/accounts/application/profile"
	"MindGraph/internal/modules/accounts/domain/entity"
	platform "MindGraph/internal/platform/postgres"
)

type AccountRepository struct{ db platform.DBTX }

func NewAccountRepository(db platform.DBTX) *AccountRepository { return &AccountRepository{db: db} }

func (r *AccountRepository) CreateUser(ctx context.Context, user entity.User) error {
	_, err := r.db.Exec(ctx, `INSERT INTO users (id,username,email,password_hash,created_at,updated_at)
 VALUES ($1,$2,$3,$4,$5,$6)`, user.ID, user.Username, user.Email, user.PasswordHash, user.CreatedAt, user.UpdatedAt)
	return checkEmailConflict(err)
}

func (r *AccountRepository) CredentialsByEmail(ctx context.Context, email string) (entity.User, error) {
	var user entity.User
	err := r.db.QueryRow(ctx, `SELECT id,password_hash FROM users WHERE email=$1`, email).Scan(&user.ID, &user.PasswordHash)
	return user, notFound(err)
}

// LockCredentials holds the matching user row until the caller's transaction ends.
func (r *AccountRepository) LockCredentials(ctx context.Context, id uuid.UUID, email, hash string) error {
	var matchedID uuid.UUID
	err := r.db.QueryRow(ctx, `SELECT id FROM users WHERE id=$1 AND email=$2 AND password_hash=$3 FOR UPDATE`, id, email, hash).Scan(&matchedID)
	return notFound(err)
}

func (r *AccountRepository) FindProfile(ctx context.Context, id uuid.UUID) (entity.User, error) {
	return readProfile(r.db.QueryRow(ctx, `SELECT id,username,email,created_at,updated_at FROM users WHERE id=$1`, id))
}

func (r *AccountRepository) UpdateProfile(ctx context.Context, id uuid.UUID, username, email *string) (entity.User, error) {
	user, err := readProfile(r.db.QueryRow(ctx, `UPDATE users SET username=COALESCE($2,username),email=COALESCE($3,email),
 updated_at=now() WHERE id=$1 RETURNING id,username,email,created_at,updated_at`, id, username, email))
	return user, checkEmailConflict(err)
}

func checkEmailConflict(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == uniqueViolation && pgErr.ConstraintName == emailConstraint {
		return application.ErrEmailTaken
	}
	return err
}

func readProfile(row pgx.Row) (entity.User, error) {
	var u entity.User
	err := row.Scan(&u.ID, &u.Username, &u.Email, &u.CreatedAt, &u.UpdatedAt)
	return u, notFound(err)
}

func (r *AccountRepository) DeleteUser(ctx context.Context, id uuid.UUID) error {
	result, err := r.db.Exec(ctx, `DELETE FROM users WHERE id=$1`, id)
	if err == nil && result.RowsAffected() == 0 {
		return application.ErrNotFound
	}
	return err
}

func (r *AccountRepository) PasswordHash(ctx context.Context, id uuid.UUID) (string, error) {
	var hash string
	err := r.db.QueryRow(ctx, `SELECT password_hash FROM users WHERE id=$1`, id).Scan(&hash)
	return hash, notFound(err)
}

func (r *AccountRepository) ReplacePasswordHash(ctx context.Context, id uuid.UUID, oldHash, newHash string) error {
	result, err := r.db.Exec(ctx, `UPDATE users SET password_hash=$3,updated_at=now() WHERE id=$1 AND password_hash=$2`, id, oldHash, newHash)
	if err == nil && result.RowsAffected() == 0 {
		return application.ErrPasswordChanged
	}
	return err
}

func (r *AccountRepository) FindSettings(ctx context.Context, id uuid.UUID) (entity.UserSettings, error) {
	return readSettings(r.db.QueryRow(ctx, `SELECT u.id,COALESCE(s.language,$2),COALESCE(s.timezone,$3),
 COALESCE(s.created_at,u.created_at),COALESCE(s.updated_at,u.created_at)
 FROM users u LEFT JOIN user_settings s ON s.user_id=u.id WHERE u.id=$1`, id, entity.DefaultLanguage, entity.DefaultTimezone))
}

func (r *AccountRepository) UpdateSettings(ctx context.Context, id uuid.UUID, locale, zone *string) (entity.UserSettings, error) {
	return readSettings(r.db.QueryRow(ctx, `INSERT INTO user_settings (user_id,language,timezone,created_at,updated_at)
 SELECT id,COALESCE($2::text,$4),COALESCE($3::text,$5),created_at,now()
 FROM users WHERE id=$1 FOR KEY SHARE
 ON CONFLICT (user_id) DO UPDATE SET language=COALESCE($2,user_settings.language),
 timezone=COALESCE($3,user_settings.timezone),updated_at=now()
 RETURNING user_id,language,timezone,created_at,updated_at`, id, locale, zone, entity.DefaultLanguage, entity.DefaultTimezone))
}

func readSettings(row pgx.Row) (entity.UserSettings, error) {
	var s entity.UserSettings
	err := row.Scan(&s.UserID, &s.Language, &s.Timezone, &s.CreatedAt, &s.UpdatedAt)
	return s, notFound(err)
}

func notFound(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return application.ErrNotFound
	}
	return err
}
