package clustering

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"MindGraph/internal/modules/clustering/application"
	"MindGraph/internal/modules/clustering/infrastructure/analysis"
	"MindGraph/internal/modules/clustering/infrastructure/postgres"
	"MindGraph/internal/platform/model"
	platform "MindGraph/internal/platform/postgres"
)

func NewAssignment(tx pgx.Tx, candidates application.CandidateReader, settings application.AssignmentSettings) *application.ClusterThoughts {
	return application.NewClusterThoughts(postgres.NewRepository(tx), candidates, settings)
}

func NewClusters(db platform.DBTX, within application.WriteScope) *application.Clusters {
	return application.NewClusters(postgres.NewStore(db), within)
}

func NewWrites(db platform.DBTX, refresh func(context.Context, uuid.UUID) error) application.Writes {
	return application.Writes{Store: postgres.NewStore(db), RefreshGraph: refresh}
}

func NewAnalyzer(generator model.JSONGenerator, maxTokens int64) *analysis.Analyzer {
	return analysis.NewAnalyzer(generator, maxTokens)
}
