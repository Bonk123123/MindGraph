package api

import (
	"context"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/config"
	"MindGraph/internal/bootstrap/models"
	apppostgres "MindGraph/internal/bootstrap/postgres"
	"MindGraph/internal/modules/accounts"
	authhttp "MindGraph/internal/modules/accounts/delivery/http/auth"
	userhttp "MindGraph/internal/modules/accounts/delivery/http/profile"
	"MindGraph/internal/modules/clustering"
	clusterhttp "MindGraph/internal/modules/clustering/delivery/http"
	graphhttp "MindGraph/internal/modules/graph/delivery/http"
	"MindGraph/internal/modules/journal"
	journalcommand "MindGraph/internal/modules/journal/application/command"
	journalhttp "MindGraph/internal/modules/journal/delivery/http"
	"MindGraph/internal/modules/thinking"
	thinkingcommand "MindGraph/internal/modules/thinking/application/command"
	thinkinghttp "MindGraph/internal/modules/thinking/delivery/http"
	"MindGraph/internal/platform/password"
)

func NewAPIHandler(db *pgxpool.Pool) (http.Handler, error) {
	if db == nil {
		return newWithoutDatabase(), nil
	}

	auth, users, err := accounts.NewServices(db, password.Bcrypt{}, apppostgres.WithUserGraphLock(db), func(ctx context.Context) (time.Duration, time.Duration, error) {
		cfg, err := config.LoadRuntime(ctx, db)
		return time.Duration(cfg.Sessions.AccessTTLSeconds) * time.Second, time.Duration(cfg.Sessions.RefreshTTLSeconds) * time.Second, err
	})
	if err != nil {
		return nil, err
	}
	thoughts := thinking.NewThoughts(db, journal.NewSources(db), apppostgres.ThoughtWrites(db))
	createEntry := journalcommand.NewCreateEntryHandler(apppostgres.NewEntryStore(db))
	entries := journal.NewEntries(db, apppostgres.EntryMutations(db))
	relations := thinking.NewRelations(db, apppostgres.RelationWrites(db))
	clusters := clustering.NewClusters(db, apppostgres.ClusterWrites(db))

	return NewRouter(
		authhttp.NewHandler(auth),
		journalhttp.NewEntryHandler(createEntry, entries).Register,
		thinkinghttp.NewHandler(thoughts).Register,
		userhttp.NewHandler(users).Register,
		thinkinghttp.NewRelationHandler(relations).Register,
		clusterhttp.NewHandler(clusters).Register,
		graphhttp.NewHandler(apppostgres.NewGraphs(db)).Register,
		thinkinghttp.RetryRoutes(thinkingcommand.NewRetryEntry(apppostgres.EntryRetries(db))),
		thinkinghttp.SearchRoutes(thinking.NewSearch(db, models.QueryEmbedding(db))),
	), nil
}
