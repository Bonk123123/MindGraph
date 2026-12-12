package job

const defaultMaxAttempts = 5

const (
	JobExtractThoughts    JobType = "extract_thoughts"
	JobGenerateEmbeddings JobType = "generate_embeddings"
	JobDiscoverRelations  JobType = "discover_relations"
	JobUpdateClusters     JobType = "update_clusters"
	JobCalculatePositions JobType = "calculate_positions"
)

const (
	JobPending   JobStatus = "pending"
	JobRunning   JobStatus = "running"
	JobRetrying  JobStatus = "retrying"
	JobCompleted JobStatus = "completed"
	JobFailed    JobStatus = "failed"
	JobCancelled JobStatus = "cancelled"
)
