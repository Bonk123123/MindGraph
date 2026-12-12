package integration

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/api"
	"MindGraph/internal/bootstrap/postgres"
	"MindGraph/internal/bootstrap/worker"
	graphhttp "MindGraph/internal/modules/graph/delivery/http"
	journalcommand "MindGraph/internal/modules/journal/application/command"
	journalport "MindGraph/internal/modules/journal/application/port"
)

func TestWorkerProcessesEntryPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	requestedModel := make(chan string, 2)
	model := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/api/chat":
			var body struct{ Model string }
			if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
				t.Error(err)
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			select {
			case requestedModel <- body.Model:
			default:
			}
			const thought = `{"thoughts":[{"title":"Go notes","content":"Learn Go","type":"idea","source_text":"Learn Go"}]}`
			fmt.Fprintf(w, `{"done":true,"message":{"content":%q}}`, thought)
		case "/api/embed":
			var body struct{ Input []string }
			if err := json.NewDecoder(r.Body).Decode(&body); err != nil || len(body.Input) != 1 || body.Input[0] != "Go notes\n\nLearn Go" {
				t.Errorf("unexpected embedding input %+v, error %v", body, err)
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			fmt.Fprint(w, `{"model":"test-embedding","embeddings":[[1,0]]}`)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(model.Close)
	t.Setenv("DATABASE_URL", dsn)

	ctx, stop := context.WithTimeout(t.Context(), 15*time.Second)
	defer stop()
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	publish := func(modelName string, spacing, maxAttempts int, positionJitter float64) {
		t.Helper()
		var version int64
		err := pool.QueryRow(ctx, `
			INSERT INTO runtime_configs (config)
			SELECT config || jsonb_build_object(
				'analysis', (config->'analysis') || jsonb_build_object(
					'provider', 'ollama', 'ollama_base_url', $1::text, 'ollama_model', $2::text),
				'graph', (config->'graph') || jsonb_build_object('node_spacing', $3::int, 'position_jitter', $5::float8),
				'worker', (config->'worker') || jsonb_build_object('max_attempts', $4::int)
			)
			FROM runtime_configs ORDER BY version DESC LIMIT 1
			RETURNING version
		`, model.URL, modelName, spacing, maxAttempts, positionJitter).Scan(&version)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			if _, err := pool.Exec(context.Background(), "DELETE FROM runtime_configs WHERE version = $1", version); err != nil {
				t.Error(err)
			}
		})
	}
	publish("test-v1", 180, 5, 0)
	handler, err := api.NewAPIHandler(pool)
	if err != nil {
		t.Fatal(err)
	}
	access := register(t, handler, uuid.NewString()+"@example.test").AccessToken
	t.Cleanup(func() {
		send(t, handler, http.MethodDelete, "/users/me", access, "", http.StatusNoContent)
	})
	user := decode[profileResponse](t, send(t, handler, http.MethodGet, "/users/me", access, "", http.StatusOK))
	failure := errors.New("queue unavailable")
	create := journalcommand.NewCreateEntryHandler(rejectEnqueue{postgres.NewEntryStore(pool), failure})
	_, err = create.Execute(ctx, journalcommand.CreateEntryCommand{UserID: user.ID, Content: "Learn Go"})
	if !errors.Is(err, failure) {
		t.Fatalf("entry creation returned %v", err)
	}
	var persisted int
	if err := pool.QueryRow(ctx, "SELECT count(*) FROM entries WHERE user_id = $1", user.ID).Scan(&persisted); err != nil || persisted != 0 {
		t.Fatalf("entry write escaped rollback, count %d, error %v", persisted, err)
	}
	entryPath := createEntry(t, handler, access, "Learn Go")
	entryID := uuid.MustParse(strings.TrimPrefix(entryPath, "/entries/"))

	runCtx, cancel := context.WithCancel(ctx)
	done := make(chan struct{})
	var runErr error
	go func() {
		runErr = worker.Run(runCtx)
		close(done)
	}()
	t.Cleanup(func() {
		cancel()
		select {
		case <-done:
			if runErr != nil {
				t.Errorf("worker run: %v", runErr)
			}
		case <-time.After(7 * time.Second):
			t.Error("worker did not shut down")
		}
	})

	waitForExtraction := func(entryID uuid.UUID, modelName string, attempts int) {
		t.Helper()
		ticker := time.NewTicker(50 * time.Millisecond)
		defer ticker.Stop()
		for {
			var status, entryStatus string
			var maxAttempts int
			var lastError *string
			err := pool.QueryRow(ctx, `
				SELECT job.status, job.last_error, entry.status, job.max_attempts
				FROM processing_jobs job JOIN entries entry ON entry.id = job.entry_id
				WHERE job.entry_id = $1
			`, entryID).Scan(&status, &lastError, &entryStatus, &maxAttempts)
			if err != nil {
				t.Fatal(err)
			}
			if status == "completed" {
				if entryStatus != "processed" || maxAttempts != attempts {
					t.Fatalf("completed extraction left entry status %q and max_attempts %d", entryStatus, maxAttempts)
				}
				select {
				case got := <-requestedModel:
					if got != modelName {
						t.Fatalf("model = %q, want %q", got, modelName)
					}
				default:
					t.Fatal("model request was missing")
				}
				return
			}
			if lastError != nil {
				t.Fatalf("extraction job status %s, error %s", status, *lastError)
			}
			select {
			case <-ticker.C:
			case <-done:
				t.Fatalf("worker stopped before completing extraction: %v", runErr)
			case <-ctx.Done():
				t.Fatalf("job did not complete, last status %s", status)
			}
		}
	}
	waitForExtraction(entryID, "test-v1", 5)
	thoughts := decode[[]thoughtResponse](t, send(t, handler, http.MethodGet, entryPath+"/thoughts", access, "", http.StatusOK))
	graph := decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(thoughts) != 1 || len(graph.Nodes) != 1 || graph.Nodes[0].ID != thoughts[0].ID || thoughts[0].Title != "Go notes" {
		t.Fatalf("unexpected extraction result, thoughts %+v, graph %+v", thoughts, graph)
	}

	publish("test-v2", 180, 3, 0)
	nextPath := createEntry(t, handler, access, "Learn Go")
	waitForExtraction(uuid.MustParse(strings.TrimPrefix(nextPath, "/entries/")), "test-v2", 3)
	graph = decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(graph.Nodes) != 2 || graph.Nodes[1].Position.X != 180 {
		t.Fatalf("unexpected graph at 180 spacing: %+v", graph.Nodes)
	}

	publish("test-v2", 360, 3, 0)
	graph = decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(graph.Nodes) != 2 || graph.Nodes[1].Position.X != 360 {
		t.Fatalf("existing graph did not pick up node spacing of 360: %+v", graph.Nodes)
	}

	publish("test-v2", 360, 3, 0.12)
	jittered := decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(jittered.Nodes) != len(graph.Nodes) {
		t.Fatal("jitter changed the node count")
	}
	for i, node := range jittered.Nodes {
		base := graph.Nodes[i].Position
		dx := math.Abs(node.Position.X - base.X)
		dy := math.Abs(node.Position.Y - base.Y)
		if node.ID != graph.Nodes[i].ID || node.Position == base || dx > 43.2 || dy > 43.2 {
			t.Fatalf("unexpected position for %s: %+v, base %+v", node.ID, node.Position, base)
		}
	}

	var invalidVersion int64
	err = pool.QueryRow(ctx, "INSERT INTO runtime_configs (config) VALUES ('{}') RETURNING version").Scan(&invalidVersion)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err := pool.Exec(context.Background(), "DELETE FROM runtime_configs WHERE version = $1", invalidVersion); err != nil {
			t.Error(err)
		}
	})
	repeated := decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(repeated.Nodes) != len(jittered.Nodes) {
		t.Fatalf("invalid config changed the node count: %+v", repeated.Nodes)
	}
	for i, node := range jittered.Nodes {
		if node.ID != repeated.Nodes[i].ID || node.Position != repeated.Nodes[i].Position {
			t.Fatalf("position changed on repeat for %s", node.ID)
		}
	}
}

type rejectEnqueue struct {
	journalport.EntryTransactions
	failure error
}

func (s rejectEnqueue) WithinEntryCreation(ctx context.Context, run func(journalport.EntryWrites) error) error {
	return s.EntryTransactions.WithinEntryCreation(ctx, func(writes journalport.EntryWrites) error {
		writes.ScheduleExtraction = func(context.Context, uuid.UUID, uuid.UUID, int) error { return s.failure }
		return run(writes)
	})
}
