package extraction_test

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"

	sdk "github.com/openai/openai-go/v4"
	"github.com/openai/openai-go/v4/option"

	"MindGraph/internal/modules/thinking/domain/valueobject"
	"MindGraph/internal/modules/thinking/infrastructure/extraction"
	"MindGraph/internal/platform/openai"
)

type roundTripperFunc func(*http.Request) (*http.Response, error)

func (f roundTripperFunc) RoundTrip(req *http.Request) (*http.Response, error) {
	return f(req)
}

func TestThoughtAnalyzerStructuredResponse(t *testing.T) {
	const entry = "📝 Мне важен баланс."
	const output = `{"thoughts":[{"title":"Баланс","content":"Баланс важен","type":"belief","source_text":"Мне важен баланс."}]}`
	client := sdk.NewClient(option.WithAPIKey("test"), option.WithHTTPClient(&http.Client{
		Transport: roundTripperFunc(func(req *http.Request) (*http.Response, error) {
			var payload struct {
				Store *bool  `json:"store"`
				Input string `json:"input"`
				Text  struct {
					Format struct {
						Type   string `json:"type"`
						Strict bool   `json:"strict"`
					} `json:"format"`
				} `json:"text"`
			}
			if err := json.NewDecoder(req.Body).Decode(&payload); err != nil {
				t.Fatal(err)
			}
			if req.URL.Path != "/v1/responses" || payload.Input != entry || payload.Store == nil || *payload.Store ||
				payload.Text.Format.Type != "json_schema" || !payload.Text.Format.Strict {
				t.Fatalf("unexpected request: %s %+v", req.URL.Path, payload)
			}
			encodedOutput, err := json.Marshal(output)
			if err != nil {
				t.Fatal(err)
			}
			body := `{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":` +
				string(encodedOutput) + `}]}]}`
			return &http.Response{
				StatusCode: http.StatusOK,
				Header:     http.Header{"Content-Type": {"application/json"}},
				Body:       io.NopCloser(strings.NewReader(body)),
			}, nil
		}),
	}))
	analyzer := extraction.NewThoughtAnalyzer(openai.NewJSONGenerator(&client, "gpt-5-mini"), extraction.OpenAIPrompt(), 50, 8192)
	thoughts, err := analyzer.Extract(context.Background(), entry)
	if err != nil {
		t.Fatal(err)
	}
	if len(thoughts) != 1 || thoughts[0].Type != "belief" {
		t.Fatalf("unexpected thoughts: %+v", thoughts)
	}
	span, err := valueobject.LocateSource(entry, thoughts[0].SourceText, 2)
	if err != nil {
		t.Fatal(err)
	}
	if span.StartOffset != 2 || span.EndOffset != len([]rune(entry)) || span.EntryVersion != 2 {
		t.Fatalf("unexpected source span: %+v", span)
	}
}
