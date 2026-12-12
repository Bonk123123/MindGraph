package integration

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/api"
	graphhttp "MindGraph/internal/modules/graph/delivery/http"
)

func TestEntryLifecycleGraphPositionsAndSearchPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	ctx := t.Context()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	model := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/embed" {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprint(w, `{"model":"search-fixture","embeddings":[[1,0]]}`)
	}))
	t.Cleanup(model.Close)
	var configVersion int64
	err = db.QueryRow(ctx, `
		INSERT INTO runtime_configs (config)
		SELECT config || jsonb_build_object('analysis', (config->'analysis') || jsonb_build_object(
			'provider','ollama','ollama_base_url',$1::text,'ollama_embedding_model','search-fixture'))
		FROM runtime_configs ORDER BY version DESC LIMIT 1 RETURNING version
	`, model.URL).Scan(&configVersion)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err := db.Exec(context.Background(), "DELETE FROM runtime_configs WHERE version = $1", configVersion); err != nil {
			t.Error(err)
		}
	})
	handler, err := api.NewAPIHandler(db)
	if err != nil {
		t.Fatal(err)
	}
	newOwner := func() string {
		token := register(t, handler, uuid.NewString()+"@example.test").AccessToken
		t.Cleanup(func() { send(t, handler, http.MethodDelete, "/users/me", token, "", http.StatusNoContent) })
		return token
	}
	access, other := newOwner(), newOwner()
	path := createEntry(t, handler, access, "Plan a garden")
	second := createEntry(t, handler, access, "Another journal entry")
	private := createEntry(t, handler, other, "Plan a garden")
	entries := decode[[]entryResponse](t, send(t, handler, http.MethodGet, "/entries?limit=1&offset=1", access, "", http.StatusOK))
	if len(entries) != 1 || "/entries/"+entries[0].ID.String() != path {
		t.Fatalf("unexpected page: %+v, second entry %s", entries, second)
	}
	send(t, handler, http.MethodGet, "/entries?limit=0", access, "", http.StatusBadRequest)
	send(t, handler, http.MethodGet, path, other, "", http.StatusNotFound)
	send(t, handler, http.MethodPatch, path, other, `{"content":"other user"}`, http.StatusNotFound)
	send(t, handler, http.MethodDelete, path, other, "", http.StatusNotFound)
	send(t, handler, http.MethodPost, path+"/retry", other, "", http.StatusNotFound)
	send(t, handler, http.MethodPost, path+"/retry", access, "", http.StatusConflict)

	createThought := func(entryPath, token string) thoughtResponse {
		return decode[thoughtResponse](t, send(t, handler, http.MethodPost, entryPath+"/thoughts", token,
			`{"title":"Garden plan","content":"Plant basil","type":"intention","source_start":0,"source_end":4}`, http.StatusCreated))
	}
	thought, otherThought := createThought(path, access), createThought(private, other)
	if _, err := db.Exec(ctx, `
		INSERT INTO thought_embeddings (thought_id, model, embedding, created_at)
		VALUES ($1, 'search-fixture', '[1,0]', now()), ($2, 'search-fixture', '[1,0]', now())
	`, thought.ID, otherThought.ID); err != nil {
		t.Fatal(err)
	}
	type hit struct {
		Thought    thoughtResponse `json:"thought"`
		Similarity *float64        `json:"similarity"`
	}
	text := decode[[]hit](t, send(t, handler, http.MethodPost, "/search", access, `{"query":"GARDEN","mode":"text"}`, http.StatusOK))
	hybrid := decode[[]hit](t, send(t, handler, http.MethodPost, "/search", access, `{"query":"horticulture"}`, http.StatusOK))
	if len(text) != 1 || text[0].Thought.ID != thought.ID || text[0].Similarity != nil ||
		len(hybrid) != 1 || hybrid[0].Thought.ID != thought.ID || hybrid[0].Similarity == nil || *hybrid[0].Similarity != 1 {
		t.Fatalf("unexpected search results: text %+v, hybrid %+v", text, hybrid)
	}
	send(t, handler, http.MethodPost, "/search", access, `{"query":" "}`, http.StatusBadRequest)

	pinBody := fmt.Sprintf(`{"positions":[{"id":%q,"x":12,"y":-34}]}`, thought.ID.String())
	pinned := decode[graphhttp.Response](t, send(t, handler, http.MethodPut, "/graph/positions", access, pinBody, http.StatusOK))
	if len(pinned.Nodes) != 1 || !pinned.Nodes[0].Pinned || pinned.Nodes[0].Position.X != 12 || pinned.Nodes[0].Position.Y != -34 {
		t.Fatalf("pin was not stored: %+v", pinned.Nodes)
	}
	send(t, handler, http.MethodPut, "/graph/positions", access, fmt.Sprintf(
		`{"positions":[{"id":%q,"pinned":false},{"id":%q,"x":0,"y":0}]}`, thought.ID.String(), otherThought.ID.String()), http.StatusNotFound)

	entryID := uuid.MustParse(strings.TrimPrefix(path, "/entries/"))
	draftID := uuid.New()
	if _, err := db.Exec(ctx, `
		INSERT INTO thoughts (id,user_id,entry_id,title,content,type,origin,review_status,
			source_start,source_end,entry_version,importance,created_at,updated_at)
		SELECT $2,user_id,id,'Draft','Plan','idea','ai','pending',0,4,version,0.5,now(),now()
		FROM entries WHERE id=$1
	`, entryID, draftID); err != nil {
		t.Fatal(err)
	}
	updateBody := `{"content":"Plan a balcony garden"}`
	updated := decode[entryResponse](t, send(t, handler, http.MethodPatch, path, access, updateBody, http.StatusOK))
	repeated := decode[entryResponse](t, send(t, handler, http.MethodPatch, path, access, updateBody, http.StatusOK))
	if updated.Version != 2 || updated.Status != "pending" || repeated != updated {
		t.Fatalf("unexpected entry update: %+v, repeated %+v", updated, repeated)
	}
	send(t, handler, http.MethodGet, "/thoughts/"+draftID.String(), access, "", http.StatusNotFound)
	refreshed := decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(refreshed.Nodes) != 1 || refreshed.Nodes[0].ID != thought.ID || !refreshed.Nodes[0].Pinned ||
		refreshed.Nodes[0].Position != pinned.Nodes[0].Position {
		t.Fatalf("graph rebuild lost the manual thought or its pin: %+v", refreshed.Nodes)
	}
	unpin := fmt.Sprintf(`{"positions":[{"id":%q,"pinned":false}]}`, thought.ID.String())
	automatic := decode[graphhttp.Response](t, send(t, handler, http.MethodPut, "/graph/positions", access, unpin, http.StatusOK))
	if len(automatic.Nodes) != 1 || automatic.Nodes[0].Pinned {
		t.Fatalf("unpin did not restore automatic layout: %+v", automatic.Nodes)
	}

	if _, err := db.Exec(ctx, `
		UPDATE processing_jobs SET status='failed', attempts=max_attempts, last_error='test failure'
		WHERE entry_id=$1 AND entry_version=2
	`, entryID); err != nil {
		t.Fatal(err)
	}
	failed := decode[entryResponse](t, send(t, handler, http.MethodGet, path, access, "", http.StatusOK))
	if failed.Status != "failed" {
		t.Fatalf("entry status = %q, want failed", failed.Status)
	}
	send(t, handler, http.MethodPost, path+"/retry", access, "", http.StatusAccepted)
	send(t, handler, http.MethodPost, path+"/retry", access, "", http.StatusConflict)
	var attempts int
	var status string
	if err := db.QueryRow(ctx, "SELECT attempts,status FROM processing_jobs WHERE entry_id=$1 AND entry_version=2", entryID).
		Scan(&attempts, &status); err != nil || attempts != 0 || status != "pending" {
		t.Fatalf("retry left attempts=%d status=%q err=%v", attempts, status, err)
	}
	send(t, handler, http.MethodDelete, path, access, "", http.StatusNoContent)
	send(t, handler, http.MethodGet, path, access, "", http.StatusNotFound)
	send(t, handler, http.MethodGet, "/thoughts/"+thought.ID.String(), access, "", http.StatusNotFound)
	empty := decode[graphhttp.Response](t, send(t, handler, http.MethodGet, "/graph", access, "", http.StatusOK))
	if len(empty.Nodes) != 0 || len(empty.Edges) != 0 {
		t.Fatalf("graph still contains deleted data: %+v", empty)
	}
}
