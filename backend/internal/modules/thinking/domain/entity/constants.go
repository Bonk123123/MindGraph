package entity

const (
	maxTitleRunes     = 200
	maxContentRunes   = 20_000
	minImportance     = 0.0
	defaultImportance = 0.5
	maxImportance     = 1.0
)

const (
	ThoughtObservation ThoughtType = "observation"
	ThoughtBelief      ThoughtType = "belief"
	ThoughtQuestion    ThoughtType = "question"
	ThoughtHypothesis  ThoughtType = "hypothesis"
	ThoughtEmotion     ThoughtType = "emotion"
	ThoughtIdea        ThoughtType = "idea"
	ThoughtIntention   ThoughtType = "intention"
)

const (
	OriginManual EntityOrigin = "manual"
	OriginAI     EntityOrigin = "ai"
)

const (
	ReviewPending  ReviewStatus = "pending"
	ReviewAccepted ReviewStatus = "accepted"
	ReviewRejected ReviewStatus = "rejected"
)
