package entity

import "slices"

type ThoughtType string

func ThoughtTypes() []ThoughtType {
	return []ThoughtType{
		ThoughtObservation, ThoughtBelief, ThoughtQuestion, ThoughtHypothesis,
		ThoughtEmotion, ThoughtIdea, ThoughtIntention,
	}
}

func (t ThoughtType) IsValid() bool {
	return slices.Contains(ThoughtTypes(), t)
}
