package integration

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/contract"
	journal "MindGraph/internal/modules/journal/domain/entity"
	"MindGraph/internal/modules/thinking/application/command"
	semantic "MindGraph/internal/modules/thinking/application/semantics"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	processing "MindGraph/internal/modules/thinking/domain/job"
	embedding "MindGraph/internal/modules/thinking/domain/semantic/entity"
	"MindGraph/internal/modules/thinking/infrastructure/extraction"
	embedder "MindGraph/internal/modules/thinking/infrastructure/ollama"
	"MindGraph/internal/platform/ollama"
)

func TestExtractionEmbedsThoughts(t *testing.T) {
	const entryText = "I enjoy Go. I need more sleep."
	const extracted = `[{"title":"Go","content":"I like Go","type":"belief","source_text":"I enjoy Go."},{"title":"Sleep","content":"I want to sleep more","type":"intention","source_text":"I need more sleep."}]`
	tests := []struct {
		name         string
		thoughts     string
		status       int
		result       string
		wantError    string
		wantThoughts int
	}{
		{
			name: "one vector per thought", thoughts: extracted, status: http.StatusOK,
			result: `{"model":"bge-m3","embeddings":[[0.25,0.5],[0.75,1]]}`, wantThoughts: 2,
		},
		{
			name: "empty extraction skips embedding", thoughts: "[]",
		},
		{
			name: "provider failure skips save", thoughts: extracted, status: http.StatusServiceUnavailable,
			wantError: "HTTP 503",
		},
		{
			name: "partial response skips save", thoughts: extracted, status: http.StatusOK,
			result: `{"model":"bge-m3","embeddings":[[0.25,0.5]]}`, wantError: "invalid vector count",
		},
		{
			name: "inconsistent dimensions skip save", thoughts: extracted, status: http.StatusOK,
			result: `{"model":"bge-m3","embeddings":[[0.25,0.5],[0.75]]}`, wantError: "inconsistent dimensions",
		},
		{
			name: "zero vector skips save", thoughts: extracted, status: http.StatusOK,
			result: `{"model":"bge-m3","embeddings":[[0.25,0.5],[0,0]]}`, wantError: "zero embedding",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var embeddingCalls atomic.Int32
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodPost {
					t.Errorf("unexpected method %s", r.Method)
				}
				w.Header().Set("Content-Type", "application/json")
				switch r.URL.Path {
				case "/api/chat":
					var body struct {
						Format  json.RawMessage
						Options map[string]int
					}
					if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
						t.Errorf("decode chat request: %v", err)
						w.WriteHeader(http.StatusBadRequest)
						return
					}
					// The constrained decoder must generate the keys in the order shown in the prompt.
					schema := string(body.Format)
					last := -1
					for _, field := range []string{"title", "content", "type", "source_text"} {
						index := strings.Index(schema, `"`+field+`":{`)
						if index <= last {
							t.Errorf("chat schema field %q is missing or out of order", field)
							break
						}
						last = index
					}
					if body.Options["num_predict"] != 8192 {
						t.Errorf("unexpected chat generation limit: %d", body.Options["num_predict"])
					}
					fmt.Fprintf(w, `{"done":true,"message":{"content":%q}}`, `{"thoughts":`+tt.thoughts+"}")
				case "/api/embed":
					embeddingCalls.Add(1)
					var body struct {
						Model    string   `json:"model"`
						Input    []string `json:"input"`
						Truncate *bool    `json:"truncate"`
					}
					if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
						t.Errorf("decode embedding request: %v", err)
						w.WriteHeader(http.StatusBadRequest)
						return
					}
					want := []string{"Go\n\nI like Go", "Sleep\n\nI want to sleep more"}
					if body.Model != "bge-m3" || !slices.Equal(body.Input, want) || body.Truncate == nil || *body.Truncate {
						t.Errorf("unexpected embedding request: %+v", body)
					}
					if tt.status == 0 {
						t.Error("embedding called for empty extraction")
						w.WriteHeader(http.StatusBadRequest)
						return
					}
					w.WriteHeader(tt.status)
					fmt.Fprint(w, tt.result)
				default:
					t.Errorf("unexpected path %s", r.URL.Path)
					w.WriteHeader(http.StatusNotFound)
				}
			}))
			defer server.Close()

			generator, err := ollama.NewJSONGenerator(server.URL, "qwen2.5:1.5b", ollama.GenerationSettings{})
			if err != nil {
				t.Fatal(err)
			}
			thoughtAnalyzer := extraction.NewThoughtAnalyzer(generator, extraction.OllamaPrompt(), 50, 8192)
			vectorModel, err := embedder.NewEmbedder(server.URL, "bge-m3")
			if err != nil {
				t.Fatal(err)
			}
			entry, err := journal.NewEntry(uuid.New(), entryText)
			if err != nil {
				t.Fatal(err)
			}
			job := processing.NewExtractThoughtsJob(entry.UserID, entry.ID, entry.Version)
			lock := uuid.New()
			job.LockToken = &lock
			sink := &capturedExtraction{}
			worker := command.NewExtractThoughtsHandler(singleEntry{entry}, thoughtAnalyzer, semantic.NewThoughtEmbedder(vectorModel), sink, 50)

			err = worker.Execute(t.Context(), job)
			if tt.wantError != "" {
				if err == nil || !strings.Contains(err.Error(), tt.wantError) || sink.job != nil || embeddingCalls.Load() != 1 {
					t.Fatalf("got error %v, save called=%v, embedding calls=%d", err, sink.job != nil, embeddingCalls.Load())
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if sink.job != job || len(sink.thoughts) != tt.wantThoughts || len(sink.embeddings) != tt.wantThoughts {
				t.Fatalf("saved %d thoughts and %d embeddings for job %p", len(sink.thoughts), len(sink.embeddings), sink.job)
			}
			if tt.wantThoughts == 0 {
				if embeddingCalls.Load() != 0 {
					t.Fatal("embedding called for empty extraction")
				}
				return
			}
			if embeddingCalls.Load() != 1 {
				t.Fatalf("expected one embedding request, got %d", embeddingCalls.Load())
			}
			wantVectors := [][]float32{{0.25, 0.5}, {0.75, 1}}
			for i, row := range sink.embeddings {
				if row.ThoughtID != sink.thoughts[i].ID || row.Embedding.Model != "bge-m3" ||
					!slices.Equal(row.Embedding.Vector, wantVectors[i]) || row.CreatedAt.IsZero() {
					t.Fatalf("unexpected saved embedding at position %d: %+v", i, row)
				}
			}
		})
	}
}

type singleEntry struct {
	entry *journal.Entry
}

func (s singleEntry) Source(_ context.Context, userID, entryID uuid.UUID) (contract.Source, error) {
	if s.entry.UserID != userID || s.entry.ID != entryID {
		return contract.Source{}, contract.ErrSourceNotFound
	}
	return contract.Source{Content: s.entry.Content, Version: s.entry.Version}, nil
}

type capturedExtraction struct {
	job        *processing.ProcessingJob
	thoughts   []*thought.Thought
	embeddings []embedding.ThoughtEmbedding
}

func (s *capturedExtraction) SaveExtraction(_ context.Context, job *processing.ProcessingJob, thoughts []*thought.Thought, embeddings []embedding.ThoughtEmbedding) error {
	s.job, s.thoughts, s.embeddings = job, thoughts, embeddings
	return nil
}

func (s *capturedExtraction) CancelExtraction(context.Context, *processing.ProcessingJob) error {
	return fmt.Errorf("unexpected job cancellation")
}
