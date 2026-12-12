package postgres

import (
	"context"
	"errors"
	"time"

	"MindGraph/internal/modules/journal/application/contract"
	"MindGraph/internal/modules/journal/application/query"
	"MindGraph/internal/modules/journal/domain/entity"

	platform "MindGraph/internal/platform/postgres"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type EntryRepository struct {
	db platform.DBTX
}

func (r *EntryRepository) FindSource(ctx context.Context, userID, entryID uuid.UUID) (contract.Source, error) {
	const query = `SELECT content, version FROM entries WHERE user_id = $1 AND id = $2`
	var source contract.Source
	err := r.db.QueryRow(ctx, query, userID, entryID).Scan(&source.Content, &source.Version)
	if errors.Is(err, pgx.ErrNoRows) {
		err = entity.ErrNotFound
	}
	return source, err
}

func NewEntryRepository(
	db platform.DBTX,
) *EntryRepository {
	return &EntryRepository{db: db}
}

func (r *EntryRepository) Create(
	ctx context.Context,
	entry *entity.Entry,
) error {
	const query = `
        INSERT INTO entries (
            id,
            user_id,
            content,
            status,
            version,
            created_at,
            updated_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7)
    `

	_, err := r.db.Exec(
		ctx,
		query,
		entry.ID,
		entry.UserID,
		entry.Content,
		entry.Status,
		entry.Version,
		entry.CreatedAt,
		entry.UpdatedAt,
	)

	return err
}

func (r *EntryRepository) GetByID(ctx context.Context, userID uuid.UUID, entryID uuid.UUID) (*entity.Entry, error) {
	entry, err := scanEntry(r.db.QueryRow(ctx, entryWithStatus+` WHERE e.user_id = $1 AND e.id = $2`, userID, entryID))
	if errors.Is(err, pgx.ErrNoRows) {
		err = entity.ErrNotFound
	}
	return entry, err
}

const entryWithStatus = `
		SELECT e.id, e.user_id, e.content, e.status, e.version, e.created_at, e.updated_at,
			j.status, j.updated_at
		FROM entries e
		LEFT JOIN processing_jobs j ON j.entry_id = e.id AND j.user_id = e.user_id
			AND j.entry_version = e.version AND j.type = 'extract_thoughts'
`

func scanEntry(row pgx.Row) (*entity.Entry, error) {
	var entry entity.Entry
	var jobStatus *string
	var jobUpdatedAt *time.Time
	err := row.Scan(
		&entry.ID, &entry.UserID, &entry.Content, &entry.Status,
		&entry.Version, &entry.CreatedAt, &entry.UpdatedAt,
		&jobStatus, &jobUpdatedAt,
	)
	if err != nil {
		return nil, err
	}
	query.ApplyProcessingStatus(&entry, jobStatus, jobUpdatedAt)
	return &entry, nil
}

func (r *EntryRepository) List(ctx context.Context, userID uuid.UUID, limit, offset int) ([]*entity.Entry, error) {
	rows, err := r.db.Query(ctx, entryWithStatus+`
		WHERE e.user_id = $1 ORDER BY e.created_at DESC, e.id DESC LIMIT $2 OFFSET $3
	`, userID, limit, offset)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (*entity.Entry, error) { return scanEntry(row) })
}

func (r *EntryRepository) Update(ctx context.Context, entry *entity.Entry) error {
	err := r.db.QueryRow(ctx, `
		UPDATE entries SET content = $3, status = $4, version = $5, updated_at = GREATEST(updated_at, $6)
		WHERE user_id = $1 AND id = $2 AND version = $5 - 1
		RETURNING updated_at
	`, entry.UserID, entry.ID, entry.Content, entry.Status, entry.Version, entry.UpdatedAt).Scan(&entry.UpdatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return entity.ErrNotFound
	}
	return err
}

func (r *EntryRepository) Delete(ctx context.Context, userID, entryID uuid.UUID) error {
	tag, err := r.db.Exec(ctx, `DELETE FROM entries WHERE user_id = $1 AND id = $2`, userID, entryID)
	if err == nil && tag.RowsAffected() == 0 {
		return entity.ErrNotFound
	}
	return err
}

// LockVersion holds the entry row lock for the caller's transaction.
func (r *EntryRepository) LockVersion(ctx context.Context, userID, entryID uuid.UUID) (int, error) {
	const query = `SELECT version FROM entries WHERE user_id = $1 AND id = $2 FOR UPDATE`
	var version int
	err := r.db.QueryRow(ctx, query, userID, entryID).Scan(&version)
	if errors.Is(err, pgx.ErrNoRows) {
		err = entity.ErrNotFound
	}
	return version, err
}

// LockMatchingVersion prevents updates to the matching entry until the transaction ends.
func (r *EntryRepository) LockMatchingVersion(ctx context.Context, userID, entryID uuid.UUID, version int) (bool, error) {
	const query = `SELECT id FROM entries WHERE user_id = $1 AND id = $2 AND version = $3 FOR SHARE`
	var id uuid.UUID
	err := r.db.QueryRow(ctx, query, userID, entryID, version).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil, err
}
