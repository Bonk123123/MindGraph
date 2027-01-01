package gemini

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"

	platformhttp "MindGraph/internal/platform/http"
)

const modelsURL = "https://generativelanguage.googleapis.com/v1beta/models/"

type Client struct {
	key  string
	http *http.Client
}

func NewClient(key string) (*Client, error) {
	if key == "" {
		return nil, errors.New("GEMINI_API_KEY is required for Gemini")
	}
	return &Client{key: key, http: &http.Client{
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}, nil
}

type content struct {
	Parts []part `json:"parts"`
}

type part struct {
	Text    string `json:"text"`
	Thought bool   `json:"thought,omitempty"`
}

func textContent(text string) content {
	return content{Parts: []part{{Text: text}}}
}

func (c *Client) post(ctx context.Context, model, method string, payload, result any) error {
	body, err := json.Marshal(payload)
	if err != nil {
		return fmt.Errorf("encode Gemini %s request: %w", method, err)
	}
	endpoint := modelsURL + url.PathEscape(model) + ":" + method
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(body))
	if err != nil {
		return fmt.Errorf("build Gemini %s request: %w", method, err)
	}
	req.Header.Set("x-goog-api-key", c.key)
	req.Header.Set(platformhttp.ContentTypeHeader, platformhttp.JSONContentType)
	res, err := c.http.Do(req)
	if err != nil {
		return fmt.Errorf("Gemini %s request: %w", method, err)
	}
	defer res.Body.Close()
	// Error bodies can contain excerpts of the journal.
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("Gemini %s returned HTTP %d for model %q", method, res.StatusCode, model)
	}
	const limit = 16 << 20
	data, err := io.ReadAll(io.LimitReader(res.Body, limit+1))
	if err != nil {
		return fmt.Errorf("read Gemini %s response: %w", method, err)
	}
	if len(data) > limit || json.Unmarshal(data, result) != nil {
		return fmt.Errorf("invalid Gemini %s response", method)
	}
	return nil
}
