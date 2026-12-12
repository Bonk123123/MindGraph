package api

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRoutesWithoutDatabase(t *testing.T) {
	handler, err := NewAPIHandler(nil)
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		method string
		path   string
		status int
	}{
		{http.MethodPost, "/auth/register", http.StatusServiceUnavailable},
		{http.MethodGet, "/users/me/settings", http.StatusServiceUnavailable},
		{http.MethodPost, "/entries", http.StatusServiceUnavailable},
		{http.MethodGet, "/entries/example/thoughts", http.StatusServiceUnavailable},
		{http.MethodGet, "/entries/example", http.StatusServiceUnavailable},
		{http.MethodPost, "/entries/example/retry", http.StatusServiceUnavailable},
		{http.MethodGet, "/thoughts/example/relations", http.StatusServiceUnavailable},
		{http.MethodDelete, "/clusters/example/thoughts/example", http.StatusServiceUnavailable},
		{http.MethodPut, "/graph/positions", http.StatusServiceUnavailable},
		{http.MethodPost, "/search", http.StatusServiceUnavailable},
		{http.MethodGet, "/unknown", http.StatusNotFound},
	}
	for _, tt := range tests {
		t.Run(tt.method+" "+tt.path, func(t *testing.T) {
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, httptest.NewRequest(tt.method, tt.path, nil))
			if response.Code != tt.status {
				t.Fatalf("got %d, want %d", response.Code, tt.status)
			}
		})
	}
}
