package integration

import (
	"fmt"
	"net/http"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	app "MindGraph/internal/bootstrap/api"
	"MindGraph/internal/modules/thinking/domain/semantic/entity"
)

type relationResponse struct {
	ID         uuid.UUID `json:"id"`
	UserID     uuid.UUID `json:"user_id"`
	SourceID   uuid.UUID `json:"source_id"`
	TargetID   uuid.UUID `json:"target_id"`
	Similarity float64   `json:"similarity"`
	CreatedAt  time.Time `json:"created_at"`
}

func TestRelationAPI(t *testing.T) {
	api, _ := newAPI(t)
	checkRelationAPI(t, api)
}

func TestRelationAPIWithPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	pool, err := pgxpool.New(t.Context(), dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	api, err := app.NewAPIHandler(pool)
	if err != nil {
		t.Fatal(err)
	}
	checkRelationAPI(t, api)
}

func checkRelationAPI(t *testing.T, api http.Handler) {
	t.Helper()
	makeAccount := func() (string, uuid.UUID) {
		t.Helper()
		access := register(t, api, uuid.NewString()+"@example.test").AccessToken
		t.Cleanup(func() {
			send(t, api, http.MethodDelete, "/users/me", access, "", http.StatusNoContent)
		})
		profile := decode[profileResponse](t, send(t, api, http.MethodGet, "/users/me", access, "", http.StatusOK))
		return access, profile.ID
	}
	owner, ownerID := makeAccount()
	other, _ := makeAccount()
	ownerEntry := createEntry(t, api, owner, "Go notes")
	otherEntry := createEntry(t, api, other, "Other notes")
	makeThought := func(entry, access string) uuid.UUID {
		t.Helper()
		const body = `{"title":"Note","content":"Go","type":"idea","source_start":0,"source_end":2}`
		return decode[thoughtResponse](t, send(t, api, http.MethodPost, entry+"/thoughts", access, body, http.StatusCreated)).ID
	}
	a, b := makeThought(ownerEntry, owner), makeThought(ownerEntry, owner)
	foreign := makeThought(otherEntry, other)
	listPath := "/thoughts/" + a.String() + "/relations"
	payload := func(source, target uuid.UUID) string {
		return fmt.Sprintf(`{"source_id":"%s","target_id":"%s","similarity":0.8}`, source, target)
	}
	if rows := decode[[]relationResponse](t, send(t, api, http.MethodGet, listPath, owner, "", http.StatusOK)); rows == nil || len(rows) != 0 {
		t.Fatalf("expected empty array, got %+v", rows)
	}
	send(t, api, http.MethodPost, "/relations", owner, payload(a, a), http.StatusBadRequest)
	send(t, api, http.MethodPost, "/relations", owner, fmt.Sprintf(`{"source_id":"%s","target_id":"%s"}`, a, b), http.StatusBadRequest)
	send(t, api, http.MethodPost, "/relations", owner, payload(a, foreign), http.StatusNotFound)
	send(t, api, http.MethodGet, listPath, other, "", http.StatusNotFound)
	send(t, api, http.MethodGet, "/relations/invalid", owner, "", http.StatusBadRequest)

	res := send(t, api, http.MethodPost, "/relations", owner, payload(b, a), http.StatusCreated)
	relation := decode[relationResponse](t, res)
	if relation.ID == uuid.Nil || relation.UserID != ownerID || relation.Similarity != 0.8 || relation.CreatedAt.IsZero() ||
		!((relation.SourceID == a && relation.TargetID == b) || (relation.SourceID == b && relation.TargetID == a)) {
		t.Fatalf("unexpected relation: %+v", relation)
	}
	path := "/relations/" + relation.ID.String()
	checkHeader(t, res, "Location", path)
	send(t, api, http.MethodPost, "/relations", owner, payload(a, b), http.StatusConflict)
	for _, id := range []uuid.UUID{a, b} {
		res := send(t, api, http.MethodGet, "/thoughts/"+id.String()+"/relations", owner, "", http.StatusOK)
		if got := decode[[]relationResponse](t, res); len(got) != 1 || got[0].ID != relation.ID {
			t.Fatalf("unexpected relations for %s: %+v", id, got)
		}
	}
	send(t, api, http.MethodGet, path, other, "", http.StatusNotFound)
	send(t, api, http.MethodPatch, path, other, `{"similarity":0}`, http.StatusNotFound)
	send(t, api, http.MethodDelete, path, other, "", http.StatusNotFound)
	send(t, api, http.MethodPatch, path, owner, `{"similarity":1.1}`, http.StatusBadRequest)
	send(t, api, http.MethodPatch, path, owner, `{}`, http.StatusBadRequest)
	res = send(t, api, http.MethodPatch, path, owner, `{"similarity":0}`, http.StatusOK)
	updated := decode[relationResponse](t, res)
	if updated.ID != relation.ID || updated.Similarity != 0 ||
		!updated.CreatedAt.Truncate(time.Microsecond).Equal(relation.CreatedAt.Truncate(time.Microsecond)) {
		t.Fatalf("unexpected update: %+v", updated)
	}
	res = send(t, api, http.MethodGet, path, owner, "", http.StatusOK)
	if got := decode[relationResponse](t, res); got != updated {
		t.Fatalf("update was not persisted: %+v", got)
	}

	for range entity.MaxRelationsPerThought - 1 {
		thought := makeThought(ownerEntry, owner)
		send(t, api, http.MethodPost, "/relations", owner, payload(a, thought), http.StatusCreated)
	}
	res = send(t, api, http.MethodGet, listPath, owner, "", http.StatusOK)
	rows := decode[[]relationResponse](t, res)
	if len(rows) != entity.MaxRelationsPerThought || rows[0].Similarity != 0.8 || rows[len(rows)-1].ID != relation.ID {
		t.Fatalf("unexpected order or number of relations: %+v", rows)
	}
	extra := makeThought(ownerEntry, owner)
	send(t, api, http.MethodPost, "/relations", owner, payload(extra, a), http.StatusConflict)
	send(t, api, http.MethodDelete, path, owner, "", http.StatusNoContent)
	send(t, api, http.MethodGet, path, owner, "", http.StatusNotFound)
	res = send(t, api, http.MethodGet, "/thoughts/"+b.String()+"/relations", owner, "", http.StatusOK)
	if rows := decode[[]relationResponse](t, res); rows == nil || len(rows) != 0 {
		t.Fatalf("deleted relation is still listed: %+v", rows)
	}
	send(t, api, http.MethodPost, "/relations", owner, payload(extra, a), http.StatusCreated)
}
