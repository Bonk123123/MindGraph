package extraction

import _ "embed"

//go:embed prompts/extract_thoughts.txt
var prompt string

//go:embed prompts/ollama_extract_thoughts.txt
var ollamaPrompt string

func StructuredPrompt() string {
	return prompt
}

func OpenAIPrompt() string {
	return StructuredPrompt()
}

func OllamaPrompt() string {
	return ollamaPrompt
}
