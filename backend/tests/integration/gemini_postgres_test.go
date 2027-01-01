package integration

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/api"
	"MindGraph/internal/bootstrap/worker"
)

type geminiTransport func(*http.Request) (*http.Response, error)

func (f geminiTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	return f(req)
}

func TestGeminiWorkerAndSearchPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	t.Setenv("DATABASE_URL", dsn)
	t.Setenv("GEMINI_API_KEY", "fixture")
	ctx, cancel := context.WithTimeout(t.Context(), 15*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	handler, err := api.NewAPIHandler(db)
	if err != nil {
		t.Fatal(err)
	}
	token := register(t, handler, uuid.NewString()+"@example.test").AccessToken
	defer send(t, handler, http.MethodDelete, "/users/me", token, "", http.StatusNoContent)

	transport := http.DefaultTransport
	defer func() { http.DefaultTransport = transport }()
	http.DefaultTransport = geminiTransport(func(req *http.Request) (*http.Response, error) {
		if req.Header.Get("x-goog-api-key") != "fixture" || req.URL.RawQuery != "" ||
			req.URL.Host != "generativelanguage.googleapis.com" || req.Method != http.MethodPost {
			return nil, fmt.Errorf("unexpected Gemini request")
		}
		var payload struct {
			GenerationConfig struct {
				ResponseFormat struct {
					Text struct {
						MimeType string
						Schema   struct{ Required []string }
					}
				}
			}
			Requests []struct {
				Model              string
				Content            struct{ Parts []struct{ Text string } }
				EmbedContentConfig struct{ OutputDimensionality int }
			}
		}
		if err := json.NewDecoder(req.Body).Decode(&payload); err != nil {
			return nil, err
		}
		var body string
		switch req.URL.Path {
		case "/v1beta/models/gemini-3.5-flash-lite:generateContent":
			format := payload.GenerationConfig.ResponseFormat.Text
			if format.MimeType != "APPLICATION_JSON" || len(format.Schema.Required) == 0 {
				return nil, fmt.Errorf("missing response schema")
			}
			output := `{"thoughts":[{"title":"Go","content":"Learn Go","source_text":"Learn Go","type":"idea"},{"title":"Python","content":"Learn Python","source_text":"Learn Python","type":"idea"}]}`
			body = fmt.Sprintf(`{"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":%q}]}}]}`, output)
		case "/v1beta/models/gemini-embedding-2:batchEmbedContents":
			var vectors []string
			for _, input := range payload.Requests {
				if input.Model != "models/gemini-embedding-2" || input.EmbedContentConfig.OutputDimensionality != 768 || len(input.Content.Parts) != 1 {
					return nil, fmt.Errorf("invalid embedding request")
				}
				var vector string
				switch input.Content.Parts[0].Text {
				case "title: Go | text: Learn Go", "task: search result | query: programming":
					vector = "1,0"
				case "title: Python | text: Learn Python":
					vector = "0,1"
				default:
					return nil, fmt.Errorf("unexpected embedding input")
				}
				vectors = append(vectors, `{"values":[`+vector+strings.Repeat(",0", 766)+"]}")
			}
			body = `{"embeddings":[` + strings.Join(vectors, ",") + "]}"
		default:
			return nil, fmt.Errorf("unexpected Gemini endpoint")
		}
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(body))}, nil
	})

	path := createEntry(t, handler, token, "Learn Go. Learn Python.")
	id := uuid.MustParse(strings.TrimPrefix(path, "/entries/"))
	runCtx, stop := context.WithCancel(ctx)
	done := make(chan error, 1)
	go func() { done <- worker.Run(runCtx) }()
	defer func() {
		stop()
		if err := <-done; err != nil {
			t.Error(err)
		}
	}()
	for {
		var status string
		var failure *string
		if err := db.QueryRow(ctx, "SELECT status, last_error FROM processing_jobs WHERE entry_id = $1", id).Scan(&status, &failure); err != nil {
			t.Fatal(err)
		}
		if failure != nil {
			t.Fatal(*failure)
		}
		if status == "completed" {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	hits := decode[[]struct{ Thought thoughtResponse }](t, send(t, handler, http.MethodPost, "/search", token, `{"query":"programming"}`, http.StatusOK))
	if len(hits) != 1 || hits[0].Thought.Title != "Go" {
		t.Fatalf("unexpected Gemini search results: %+v", hits)
	}
}
