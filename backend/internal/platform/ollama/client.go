package ollama

import (
	"errors"
	"net/http"
	"net/url"
	"strings"
)

func NewClient(baseURL, path string) (*http.Client, string, error) {
	endpoint, err := url.Parse(baseURL)
	if err != nil || (endpoint.Scheme != "http" && endpoint.Scheme != "https") || endpoint.Hostname() == "" || endpoint.RawQuery != "" || endpoint.Fragment != "" || endpoint.User != nil {
		return nil, "", errors.New("OLLAMA_BASE_URL must be an HTTP or HTTPS base URL")
	}
	client := &http.Client{
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	return client, strings.TrimRight(endpoint.String(), "/") + path, nil
}
