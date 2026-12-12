package integration

import (
	"errors"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

type entryResponse struct {
	ID        uuid.UUID `json:"id"`
	Content   string    `json:"content"`
	Status    string    `json:"status"`
	Version   int       `json:"version"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

func createEntry(t *testing.T, api http.Handler, access, content string) string {
	t.Helper()
	res := send(t, api, http.MethodPost, "/entries", access, fmt.Sprintf(`{"content":%q}`, content), http.StatusCreated)
	entry := decode[entryResponse](t, res)
	if entry.ID == uuid.Nil || entry.Content != content || entry.Status != "pending" ||
		entry.Version != 1 || entry.CreatedAt.IsZero() || entry.UpdatedAt.IsZero() {
		t.Fatalf("unexpected entry response: %+v", entry)
	}
	path := "/entries/" + entry.ID.String()
	checkHeader(t, res, "Location", path)
	return path
}

func TestCreateEntry(t *testing.T) {
	api, store := newAPI(t)
	access := register(t, api, "owner@example.com").AccessToken

	for _, tt := range []struct {
		name, body string
		status     int
	}{
		{"malformed JSON", `{"content":`, http.StatusBadRequest},
		{"multiple JSON values", `{"content":"Note"} {}`, http.StatusBadRequest},
		{"blank content", `{"content":"   "}`, http.StatusBadRequest},
		{"null character in content", `{"content":"Note\u0000"}`, http.StatusBadRequest},
		{"content too long", fmt.Sprintf(`{"content":%q}`, strings.Repeat("x", 20_001)), http.StatusBadRequest},
		{"body too large", fmt.Sprintf(`{"content":%q}`, strings.Repeat("x", 256*1024)), http.StatusRequestEntityTooLarge},
	} {
		t.Run(tt.name, func(t *testing.T) {
			send(t, api, http.MethodPost, "/entries", access, tt.body, tt.status)
		})
	}
	if len(store.entries) != 0 {
		t.Fatal("invalid requests created entries")
	}

	path := createEntry(t, api, access, "Today I started learning Go.")
	res := send(t, api, http.MethodGet, path+"/thoughts", access, "", http.StatusOK)
	checkEmptyThoughts(t, decode[[]thoughtResponse](t, res))

	store.createEntryError = errors.New("test store failure")
	res = send(t, api, http.MethodPost, "/entries", access, `{"content":"Another entry"}`, http.StatusInternalServerError)
	if strings.Contains(res.Body.String(), store.createEntryError.Error()) {
		t.Fatal("response exposed the storage error")
	}
}

type thoughtResponse struct {
	ID           uuid.UUID `json:"id"`
	EntryID      uuid.UUID `json:"entry_id"`
	Title        string    `json:"title"`
	Content      string    `json:"content"`
	Type         string    `json:"type"`
	Origin       string    `json:"origin"`
	ReviewStatus string    `json:"review_status"`
	Importance   *float64  `json:"importance"`
	SourceStart  *int      `json:"source_start"`
	SourceEnd    int       `json:"source_end"`
	EntryVersion int       `json:"entry_version"`
	CreatedAt    time.Time `json:"created_at"`
	UpdatedAt    time.Time `json:"updated_at"`
}

func checkEmptyThoughts(t *testing.T, thoughts []thoughtResponse) {
	t.Helper()
	if thoughts == nil || len(thoughts) != 0 {
		t.Fatalf("expected an empty JSON array, got %#v", thoughts)
	}
}

func TestThoughtLifecycle(t *testing.T) {
	api, _ := newAPI(t)
	owner := register(t, api, "owner@example.com").AccessToken
	other := register(t, api, "other@example.com").AccessToken
	entry := createEntry(t, api, owner, "猫犬")
	entryID := uuid.MustParse(strings.TrimPrefix(entry, "/entries/"))
	list := entry + "/thoughts"
	const body = `{"title":" Pets ","content":"Two pets","type":"idea","source_start":0,"source_end":2}`

	send(t, api, http.MethodGet, "/entries/invalid/thoughts", owner, "", http.StatusBadRequest)
	send(t, api, http.MethodGet, list, other, "", http.StatusNotFound)
	send(t, api, http.MethodPost, list, other, body, http.StatusNotFound)
	send(t, api, http.MethodPost, list, owner, `{"title":"Pets","content":"Two pets","type":"idea","source_end":2}`, http.StatusBadRequest)
	send(t, api, http.MethodPost, list, owner, strings.Replace(body, `"source_end":2`, `"source_end":3`, 1), http.StatusBadRequest)

	res := send(t, api, http.MethodPost, list, owner, body, http.StatusCreated)
	created := decode[thoughtResponse](t, res)
	if created.ID == uuid.Nil || created.EntryID != entryID || created.Title != "Pets" ||
		created.Content != "Two pets" || created.Type != "idea" || created.Origin != "manual" ||
		created.ReviewStatus != "accepted" || created.Importance == nil || *created.Importance != 0.5 ||
		created.SourceStart == nil || *created.SourceStart != 0 || created.SourceEnd != 2 || created.EntryVersion != 1 ||
		created.CreatedAt.IsZero() || created.UpdatedAt.IsZero() {
		t.Fatalf("unexpected created thought: %+v", created)
	}
	path := "/thoughts/" + created.ID.String()
	checkHeader(t, res, "Location", path)
	res = send(t, api, http.MethodGet, list, owner, "", http.StatusOK)
	if got := decode[[]thoughtResponse](t, res); len(got) != 1 || got[0].ID != created.ID {
		t.Fatalf("unexpected entry thoughts: %+v", got)
	}
	unrelatedEntry := createEntry(t, api, owner, "A different entry.")
	res = send(t, api, http.MethodGet, unrelatedEntry+"/thoughts", owner, "", http.StatusOK)
	checkEmptyThoughts(t, decode[[]thoughtResponse](t, res))

	res = send(t, api, http.MethodGet, path, owner, "", http.StatusOK)
	if got := decode[thoughtResponse](t, res); got.ID != created.ID || got.EntryID != entryID || got.Title != "Pets" {
		t.Fatalf("unexpected thought details: %+v", got)
	}
	const changes = `{"title":" Revised ","review_status":"rejected","importance":0}`
	send(t, api, http.MethodGet, path, other, "", http.StatusNotFound)
	send(t, api, http.MethodPatch, path, other, changes, http.StatusNotFound)
	send(t, api, http.MethodDelete, path, other, "", http.StatusNotFound)
	send(t, api, http.MethodPatch, path, owner, `{}`, http.StatusBadRequest)
	send(t, api, http.MethodPatch, path, owner, `{"importance":1.1}`, http.StatusBadRequest)
	res = send(t, api, http.MethodPatch, path, owner, changes, http.StatusOK)
	updated := decode[thoughtResponse](t, res)
	if updated.ID != created.ID || updated.EntryID != entryID || updated.Title != "Revised" ||
		updated.ReviewStatus != "rejected" || updated.Importance == nil || *updated.Importance != 0 ||
		updated.Content != created.Content || updated.Type != created.Type {
		t.Fatalf("unexpected updated thought: %+v", updated)
	}
	res = send(t, api, http.MethodGet, path, owner, "", http.StatusOK)
	if got := decode[thoughtResponse](t, res); got.Title != updated.Title || got.ReviewStatus != updated.ReviewStatus ||
		got.Importance == nil || *got.Importance != *updated.Importance {
		t.Fatalf("thought update was not persisted: %+v", got)
	}

	send(t, api, http.MethodDelete, path, owner, "", http.StatusNoContent)
	send(t, api, http.MethodGet, path, owner, "", http.StatusNotFound)
	send(t, api, http.MethodDelete, path, owner, "", http.StatusNotFound)
	res = send(t, api, http.MethodGet, list, owner, "", http.StatusOK)
	checkEmptyThoughts(t, decode[[]thoughtResponse](t, res))
}
