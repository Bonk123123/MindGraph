package gemini

import (
	"io"
	"net/http"
	"strings"
	"testing"

	"MindGraph/internal/platform/model"
)

type responseTransport struct {
	status int
	body   string
}

func (r responseTransport) RoundTrip(*http.Request) (*http.Response, error) {
	return &http.Response{StatusCode: r.status, Body: io.NopCloser(strings.NewReader(r.body))}, nil
}

func TestRejectIncompleteResponses(t *testing.T) {
	client, err := NewClient("fixture-key")
	if err != nil {
		t.Fatal(err)
	}
	generator := NewJSONGenerator(client, "gemini-3.5-flash-lite")
	for _, response := range []responseTransport{
		{429, `{"error":{"message":"private entry fixture-key"}}`},
		{200, `{"promptFeedback":{"blockReason":"SAFETY"}}`},
		{200, `{"candidates":[{"finishReason":"MAX_TOKENS","content":{"parts":[{"text":"{}"}]}}]}`},
		{200, `{"candidates":[{"finishReason":"STOP","content":{"parts":[{"thought":true,"text":"internal"}]}}]}`},
	} {
		client.http.Transport = response
		_, err := generator.GenerateJSON(t.Context(), model.JSONRequest{Task: "extraction", Input: "private entry"})
		if err == nil || strings.Contains(err.Error(), "private entry") || strings.Contains(err.Error(), "fixture-key") {
			t.Fatalf("unexpected error %v", err)
		}
	}
	for _, body := range []string{`{"embeddings":[]}`, `{"embeddings":[{"values":[1,0]}]}`} {
		client.http.Transport = responseTransport{200, body}
		if _, err := client.EmbedBatch(t.Context(), "gemini-embedding-2", []string{"note"}); err == nil {
			t.Fatal("accepted missing or malformed embedding")
		}
	}
}
