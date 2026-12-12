package postgres

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/thinking/domain"
	"MindGraph/internal/modules/thinking/domain/entity"
	platform "MindGraph/internal/platform/postgres"
)

type ThoughtRepository struct {
	db platform.DBTX
}

func NewThoughtRepository(db platform.DBTX) *ThoughtRepository {
	return &ThoughtRepository{db: db}
}

// SaveAll uses the caller's transaction.
func (r *ThoughtRepository) SaveAll(ctx context.Context, thoughts []*entity.Thought) error {
	for _, thought := range thoughts {
		if err := r.Insert(ctx, thought); err != nil {
			return fmt.Errorf("save extracted thought: %w", err)
		}
	}
	return nil
}

const thoughtColumns = `id, user_id, entry_id, title, content, type, origin, review_status,
 source_start, source_end, entry_version, importance, created_at, updated_at`

func scanThought(row pgx.Row, extra ...any) (*entity.Thought, error) {
	var t entity.Thought
	fields := []any{&t.ID, &t.UserID, &t.EntryID, &t.Title, &t.Content, &t.Type,
		&t.Origin, &t.ReviewStatus, &t.SourceSpan.StartOffset, &t.SourceSpan.EndOffset,
		&t.SourceSpan.EntryVersion, &t.Importance, &t.CreatedAt, &t.UpdatedAt}
	err := row.Scan(append(fields, extra...)...)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, domain.ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	return &t, nil
}

func (r *ThoughtRepository) Insert(ctx context.Context, t *entity.Thought) error {
	const query = `
  INSERT INTO thoughts (` + thoughtColumns + `)
  VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)
 `
	_, err := r.db.Exec(ctx, query, t.ID, t.UserID, t.EntryID, t.Title, t.Content,
		t.Type, t.Origin, t.ReviewStatus, t.SourceSpan.StartOffset, t.SourceSpan.EndOffset,
		t.SourceSpan.EntryVersion, t.Importance, t.CreatedAt, t.UpdatedAt)
	return err
}

func (r *ThoughtRepository) Get(ctx context.Context, userID, id uuid.UUID) (*entity.Thought, error) {
	return scanThought(r.db.QueryRow(ctx, `SELECT `+thoughtColumns+` FROM thoughts WHERE user_id = $1 AND id = $2`, userID, id))
}

func (r *ThoughtRepository) ListByEntry(ctx context.Context, userID, entryID uuid.UUID) ([]*entity.Thought, error) {
	rows, err := r.db.Query(ctx, `SELECT `+thoughtColumns+` FROM thoughts WHERE user_id = $1 AND entry_id = $2 ORDER BY created_at, id`, userID, entryID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	thoughts := make([]*entity.Thought, 0)
	for rows.Next() {
		thought, err := scanThought(rows)
		if err != nil {
			return nil, err
		}
		thoughts = append(thoughts, thought)
	}
	return thoughts, rows.Err()
}

func (r *ThoughtRepository) Update(ctx context.Context, userID, id uuid.UUID, changes entity.Changes) (*entity.Thought, error) {
	const query = `
  UPDATE thoughts SET title = COALESCE($3, title), content = COALESCE($4, content),
   type = COALESCE($5, type), review_status = COALESCE($6, review_status),
   importance = COALESCE($7, importance), updated_at = clock_timestamp()
  WHERE user_id = $1 AND id = $2
  RETURNING ` + thoughtColumns
	return scanThought(r.db.QueryRow(ctx, query, userID, id, changes.Title, changes.Content,
		changes.Type, changes.ReviewStatus, changes.Importance))
}

func (r *ThoughtRepository) Delete(ctx context.Context, userID, id uuid.UUID) error {
	result, err := r.db.Exec(ctx, `DELETE FROM thoughts WHERE user_id = $1 AND id = $2`, userID, id)
	if err != nil {
		return err
	}
	if result.RowsAffected() == 0 {
		return domain.ErrNotFound
	}
	return nil
}

func (r *ThoughtRepository) DiscardEntryDrafts(ctx context.Context, userID, entryID uuid.UUID, version int) error {
	_, err := r.db.Exec(ctx, `
		DELETE FROM thoughts WHERE user_id = $1 AND entry_id = $2 AND entry_version < $3
			AND origin = 'ai' AND review_status = 'pending' AND updated_at = created_at
	`, userID, entryID, version)
	return err
}
