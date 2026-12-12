package journal

import (
	"context"

	"MindGraph/internal/modules/journal/application/command"
	"MindGraph/internal/modules/journal/application/query"
	"MindGraph/internal/modules/journal/domain/entity"
	"MindGraph/internal/modules/journal/infrastructure/postgres"
	platform "MindGraph/internal/platform/postgres"
)

func NewSources(db platform.DBTX) *query.Sources {
	return query.NewSources(postgres.NewEntryRepository(db))
}

func NewEntryWriter(db platform.DBTX) func(context.Context, *entity.Entry) error {
	return postgres.NewEntryRepository(db).Create
}

func NewEntries(db platform.DBTX, within command.MutationScope) *command.Entries {
	return command.NewEntries(postgres.NewEntryRepository(db), within)
}

func NewEntryMutation(db platform.DBTX) command.Mutation {
	repo := postgres.NewEntryRepository(db)
	return command.Mutation{Get: repo.GetByID, Update: repo.Update, Delete: repo.Delete}
}
