package graph

import (
	"MindGraph/internal/modules/graph/application"
	"MindGraph/internal/modules/graph/infrastructure/postgres"
	platform "MindGraph/internal/platform/postgres"
)

func NewSnapshots(db platform.DBTX) application.SnapshotStore {
	return postgres.NewStore(db)
}
