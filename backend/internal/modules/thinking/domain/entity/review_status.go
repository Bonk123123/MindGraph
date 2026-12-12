package entity

type ReviewStatus string

func (s ReviewStatus) IsValid() bool {
	switch s {
	case ReviewPending, ReviewAccepted, ReviewRejected:
		return true
	default:
		return false
	}
}
