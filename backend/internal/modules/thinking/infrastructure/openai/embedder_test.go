package openai

import (
	"encoding/json"
	"io"
	"net/http"
	"slices"
	"strings"
	"testing"

	sdk "github.com/openai/openai-go/v4"
	"github.com/openai/openai-go/v4/option"
)

type roundTripperFunc func(*http.Request) (*http.Response, error)

func (f roundTripperFunc) RoundTrip(req *http.Request) (*http.Response, error) {
	return f(req)
}

func TestEmbedderUsesResponseIndices(t *testing.T) {
	texts := []string{"first", "second"}
	for _, tt := range []struct {
		name string
		data string
		ok   bool
	}{
		{
			name: "out of order",
			data: `[{"index":1,"embedding":[0.75,1]},{"index":0,"embedding":[0.25,0.5]}]`,
			ok:   true,
		},
		{
			name: "duplicate index",
			data: `[{"index":1,"embedding":[0.75,1]},{"index":1,"embedding":[0.25,0.5]}]`,
		},
		{
			name: "missing index",
			data: `[{"index":1,"embedding":[0.75,1]},{"embedding":[0.25,0.5]}]`,
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			client := sdk.NewClient(option.WithAPIKey("test"), option.WithHTTPClient(&http.Client{
				Transport: roundTripperFunc(func(req *http.Request) (*http.Response, error) {
					var body struct {
						Model  string   `json:"model"`
						Input  []string `json:"input"`
						Format string   `json:"encoding_format"`
					}
					if err := json.NewDecoder(req.Body).Decode(&body); err != nil {
						t.Fatal(err)
					}
					if req.URL.Path != "/v1/embeddings" || req.Method != http.MethodPost ||
						body.Model != "text-embedding-3-small" || !slices.Equal(body.Input, texts) || body.Format != "float" {
						t.Fatalf("unexpected request %s %s: %+v", req.Method, req.URL.Path, body)
					}
					return &http.Response{
						StatusCode: http.StatusOK,
						Header:     http.Header{"Content-Type": {"application/json"}},
						Body:       io.NopCloser(strings.NewReader(`{"model":"text-embedding-3-small","data":` + tt.data + "}")),
					}, nil
				}),
			}))

			vectors, model, err := NewEmbedder(&client, "text-embedding-3-small").Embed(t.Context(), texts)
			if !tt.ok {
				if err == nil || !strings.Contains(err.Error(), "invalid vector index") {
					t.Fatalf("expected invalid index error, got %v", err)
				}
				return
			}
			if err != nil || model != "text-embedding-3-small" || len(vectors) != 2 ||
				!slices.Equal(vectors[0], []float32{0.25, 0.5}) || !slices.Equal(vectors[1], []float32{0.75, 1}) {
				t.Fatalf("Embed returned %v, %q, %v", vectors, model, err)
			}
		})
	}
}
