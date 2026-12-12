package dto

import thought "MindGraph/internal/modules/thinking/domain/entity"

type ExtractedThought struct {
	Title      string
	Content    string
	Type       string
	SourceText string
}

func ThoughtTypes() []thought.ThoughtType {
	return thought.ThoughtTypes()
}
