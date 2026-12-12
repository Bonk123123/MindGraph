package entity

const (
	maxEntryRunes  = 20_000
	initialVersion = 1
)

const (
	EntryPending    EntryStatus = "pending"
	EntryProcessing EntryStatus = "processing"
	EntryProcessed  EntryStatus = "processed"
	EntryFailed     EntryStatus = "failed"
	EntryOutdated   EntryStatus = "outdated"
)
