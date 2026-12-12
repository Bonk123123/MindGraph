package integration

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	app "MindGraph/internal/bootstrap/api"
)

func TestAPIRoutes(t *testing.T) {
	api, _ := newAPI(t)
	access := register(t, api, "routes@example.com").AccessToken
	withoutDB, err := app.NewAPIHandler(nil)
	if err != nil {
		t.Fatal(err)
	}
	const id = "e9cbeee7-433a-471d-a07f-29db3a4d5fb6"

	routes := []struct {
		method, path string
		public       bool
	}{
		{method: http.MethodPost, path: "/auth/register", public: true},
		{method: http.MethodPost, path: "/auth/login", public: true},
		{method: http.MethodPost, path: "/auth/refresh", public: true},
		{method: http.MethodPost, path: "/auth/logout", public: true},
		{method: http.MethodGet, path: "/users/me"},
		{method: http.MethodPatch, path: "/users/me"},
		{method: http.MethodDelete, path: "/users/me"},
		{method: http.MethodPut, path: "/users/me/password"},
		{method: http.MethodGet, path: "/users/me/settings"},
		{method: http.MethodPatch, path: "/users/me/settings"},
		{method: http.MethodPost, path: "/entries"},
		{method: http.MethodGet, path: "/entries/" + id + "/thoughts"},
		{method: http.MethodPost, path: "/entries/" + id + "/thoughts"},
		{method: http.MethodGet, path: "/thoughts/" + id},
		{method: http.MethodPatch, path: "/thoughts/" + id},
		{method: http.MethodDelete, path: "/thoughts/" + id},
		{method: http.MethodGet, path: "/entries"},
		{method: http.MethodGet, path: "/entries/" + id},
		{method: http.MethodPatch, path: "/entries/" + id},
		{method: http.MethodDelete, path: "/entries/" + id},
		{method: http.MethodPost, path: "/entries/" + id + "/retry"},
		{method: http.MethodGet, path: "/thoughts/" + id + "/relations"},
		{method: http.MethodPost, path: "/relations"},
		{method: http.MethodGet, path: "/relations/" + id},
		{method: http.MethodPatch, path: "/relations/" + id},
		{method: http.MethodDelete, path: "/relations/" + id},
		{method: http.MethodGet, path: "/clusters"},
		{method: http.MethodGet, path: "/clusters/" + id},
		{method: http.MethodPatch, path: "/clusters/" + id},
		{method: http.MethodDelete, path: "/clusters/" + id},
		{method: http.MethodGet, path: "/clusters/" + id + "/thoughts"},
		{method: http.MethodDelete, path: "/clusters/" + id + "/thoughts/" + id},
		{method: http.MethodGet, path: "/graph"},
		{method: http.MethodPut, path: "/graph/positions"},
		{method: http.MethodPost, path: "/search"},
	}

	for _, route := range routes {
		t.Run(route.method+" "+route.path, func(t *testing.T) {
			if route.public {
				send(t, api, route.method, route.path, "", "{", http.StatusBadRequest)
			} else {
				res := send(t, api, route.method, route.path, "", "", http.StatusUnauthorized)
				checkHeader(t, res, "WWW-Authenticate", "Bearer")
			}

			send(t, withoutDB, route.method, route.path, "", "", http.StatusServiceUnavailable)
		})
	}

	send(t, api, http.MethodGet, "/unknown", access, "", http.StatusNotFound)
	res := send(t, api, http.MethodPut, "/entries", access, "", http.StatusMethodNotAllowed)
	checkHeader(t, res, "Allow", "GET, HEAD, POST")
}

func send(t *testing.T, api http.Handler, method, path, token, body string, status int) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res := httptest.NewRecorder()
	api.ServeHTTP(res, req)
	if res.Code != status {
		t.Fatalf("%s %s: got status %d, want %d, body: %s", method, path, res.Code, status, res.Body)
	}
	if status == http.StatusNoContent && res.Body.Len() != 0 {
		t.Fatalf("%s %s: unexpected body for 204: %s", method, path, res.Body)
	}
	return res
}

func checkHeader(t *testing.T, res *httptest.ResponseRecorder, name, want string) {
	t.Helper()
	if got := res.Header().Get(name); got != want {
		t.Fatalf("header %s: got %q, want %q", name, got, want)
	}
}

func decode[T any](t *testing.T, res *httptest.ResponseRecorder) T {
	t.Helper()
	checkHeader(t, res, "Content-Type", "application/json")
	var value T
	if err := json.Unmarshal(res.Body.Bytes(), &value); err != nil {
		t.Fatalf("decode response: %v, body: %s", err, res.Body)
	}
	return value
}
