package config

import (
	"os"
	"strings"
	"time"
)

const (
	DatabaseConnectTimeout = 5 * time.Second
	HTTPReadHeaderTimeout  = 5 * time.Second
	HTTPShutdownTimeout    = 10 * time.Second

	ProviderOllama = "ollama"
	ProviderOpenAI = "openai"
	ProviderGemini = "gemini"
)

type API struct {
	DatabaseURL string
	Addr        string
	RunWorker   bool
}

func LoadAPI() API {
	addr := os.Getenv("HTTP_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8080"
	}
	return API{DatabaseURL: DatabaseURL(), Addr: addr, RunWorker: os.Getenv("RUN_WORKER") == "true"}
}

func DatabaseURL() string { return os.Getenv("DATABASE_URL") }

func OpenAIAPIKey() string { return strings.TrimSpace(os.Getenv("OPENAI_API_KEY")) }

func GeminiAPIKey() string { return strings.TrimSpace(os.Getenv("GEMINI_API_KEY")) }
