package extraction

import _ "embed"

//go:embed prompts/extract_thoughts.txt
var prompt string

//go:embed prompts/ollama_extract_thoughts.txt
var ollamaPrompt string

func OpenAIPrompt() string {
	return prompt
}

func OllamaPrompt() string {
	return ollamaPrompt
}
