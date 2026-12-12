package integration

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	journal "MindGraph/internal/modules/journal/domain/entity"
	journalpostgres "MindGraph/internal/modules/journal/infrastructure/postgres"
	semanticapp "MindGraph/internal/modules/thinking/application/semantics"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	semantic "MindGraph/internal/modules/thinking/domain/semantic/entity"
	"MindGraph/internal/modules/thinking/domain/valueobject"
	semanticpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
	thoughtpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
)

func TestRelationsPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	ctx := t.Context()
	conn, err := pgx.Connect(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(context.Background())
	tx, err := conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())

	makeEntry := func() *journal.Entry {
		t.Helper()
		id := uuid.New()
		if _, err := tx.Exec(ctx, `INSERT INTO users VALUES ($1,'Test',$2,'fixture',now(),now())`, id, id.String()+"@example.test"); err != nil {
			t.Fatal(err)
		}
		entry, err := journal.NewEntry(id, "note")
		if err != nil {
			t.Fatal(err)
		}
		if err := journalpostgres.NewEntryRepository(tx).Create(ctx, entry); err != nil {
			t.Fatal(err)
		}
		return entry
	}
	embed := func(entry *journal.Entry, model string, vector []float32) semantic.ThoughtEmbedding {
		t.Helper()
		span := valueobject.SourceSpan{StartOffset: 0, EndOffset: 4, EntryVersion: entry.Version}
		value, err := thought.NewAIThought(entry.UserID, entry.ID, "Note", "note", thought.ThoughtIdea, span)
		if err != nil {
			t.Fatal(err)
		}
		if err := thoughtpostgres.NewThoughtRepository(tx).Insert(ctx, value); err != nil {
			t.Fatal(err)
		}
		result := semantic.ThoughtEmbedding{
			ThoughtID: value.ID, Embedding: semantic.Embedding{Model: model, Vector: vector}, CreatedAt: time.Now(),
		}
		if err := semanticpostgres.NewThoughtEmbeddingRepository(tx).SaveAll(ctx, []semantic.ThoughtEmbedding{result}); err != nil {
			t.Fatal(err)
		}
		return result
	}

	owner, other := makeEntry(), makeEntry()
	for range semantic.MaxRelationsPerThought + 3 {
		embed(owner, "fixture", []float32{0.8, 0.6})
	}
	embed(owner, "fixture", []float32{0, 1})
	embed(owner, "fixture", []float32{1, 0, 0})
	embed(owner, "another-model", []float32{1, 0})
	embed(other, "fixture", []float32{1, 0})
	fresh := embed(owner, "fixture", []float32{1, 0})
	repo := semanticpostgres.NewRelationRepository(tx)
	for range 2 {
		if err := semanticapp.RelateEmbeddings(ctx, repo, owner.UserID, []uuid.UUID{fresh.ThoughtID}, semantic.DefaultRelationPolicy()); err != nil {
			t.Fatal(err)
		}
	}
	var total, matching int
	err = tx.QueryRow(ctx, `
		SELECT count(*), count(*) FILTER (
			WHERE $2 IN (source_id, target_id) AND similarity BETWEEN 0.799 AND 0.801
		)
		FROM relations WHERE user_id = $1
	`, owner.UserID, fresh.ThoughtID).Scan(&total, &matching)
	if err != nil || total != semantic.MaxRelationsPerThought || matching != total {
		t.Fatalf("relations: total=%d matching=%d err=%v", total, matching, err)
	}
	if err := thoughtpostgres.NewThoughtRepository(tx).Delete(ctx, owner.UserID, fresh.ThoughtID); err != nil {
		t.Fatal(err)
	}
	err = tx.QueryRow(ctx, "SELECT count(*) FROM relations WHERE user_id = $1", owner.UserID).Scan(&total)
	if err != nil || total != 0 {
		t.Fatalf("relations after deletion: total=%d err=%v", total, err)
	}
}
