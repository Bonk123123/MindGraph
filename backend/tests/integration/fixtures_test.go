package integration

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"

	app "MindGraph/internal/bootstrap/api"
	userapp "MindGraph/internal/modules/accounts/application/profile"
	authapp "MindGraph/internal/modules/accounts/application/sessions"
	authhttp "MindGraph/internal/modules/accounts/delivery/http/auth"
	userhttp "MindGraph/internal/modules/accounts/delivery/http/profile"
	user "MindGraph/internal/modules/accounts/domain/entity"
	clusterhttp "MindGraph/internal/modules/clustering/delivery/http"
	graphhttp "MindGraph/internal/modules/graph/delivery/http"
	entrycommand "MindGraph/internal/modules/journal/application/command"
	"MindGraph/internal/modules/journal/application/contract"
	entryport "MindGraph/internal/modules/journal/application/port"
	entryhttp "MindGraph/internal/modules/journal/delivery/http"
	journal "MindGraph/internal/modules/journal/domain/entity"
	semanticapp "MindGraph/internal/modules/thinking/application/semantics"
	thoughtapp "MindGraph/internal/modules/thinking/application/thoughts"
	thinkinghttp "MindGraph/internal/modules/thinking/delivery/http"
	"MindGraph/internal/modules/thinking/domain"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	semanticentity "MindGraph/internal/modules/thinking/domain/semantic/entity"
	"MindGraph/internal/platform/password"
)

func newAPI(t *testing.T) (http.Handler, *journalStore) {
	t.Helper()
	accounts := &accountStore{
		users:    make(map[uuid.UUID]user.User),
		sessions: make(map[user.TokenHash]storedSession),
		settings: make(map[uuid.UUID]user.UserSettings),
	}
	documents := &journalStore{
		entries:  make(map[uuid.UUID]journal.Entry),
		thoughts: make(map[uuid.UUID]thought.Thought),
	}
	hasher := password.Bcrypt{}
	auth, err := authapp.NewService(accounts, hasher, func(context.Context) (time.Duration, time.Duration, error) {
		return 15 * time.Minute, 30 * 24 * time.Hour, nil
	})
	if err != nil {
		t.Fatal(err)
	}
	users := userapp.NewService(accounts, hasher)
	thoughts := thoughtapp.NewService(documents, documents, documents.WithinThoughtWrite)
	entries := entrycommand.NewCreateEntryHandler(documents)
	relationRows := &relationStore{thoughts: documents, rows: make(map[uuid.UUID]semanticentity.Relation)}
	relations := semanticapp.NewRelations(relationRows, relationRows.WithinWrite)
	return app.NewRouter(
		authhttp.NewHandler(auth),
		entryhttp.NewEntryHandler(entries, nil).Register,
		thinkinghttp.NewHandler(thoughts).Register,
		userhttp.NewHandler(users).Register,
		thinkinghttp.NewRelationHandler(relations).Register,
		clusterhttp.NewHandler(nil).Register,
		graphhttp.NewHandler(nil).Register,
		thinkinghttp.RetryRoutes(nil),
		thinkinghttp.SearchRoutes(nil),
	), documents
}

type accountStore struct {
	users    map[uuid.UUID]user.User
	sessions map[user.TokenHash]storedSession
	settings map[uuid.UUID]user.UserSettings
}

type storedSession struct {
	userID uuid.UUID
	token  user.Session
}

func (s *accountStore) Register(ctx context.Context, account user.User, tokens user.Session) error {
	if _, err := s.UserByEmail(ctx, account.Email); err == nil {
		return authapp.ErrEmailTaken
	}
	s.users[account.ID] = account
	s.settings[account.ID] = user.UserSettings{
		UserID: account.ID, Language: "en", Timezone: "UTC",
		CreatedAt: account.CreatedAt, UpdatedAt: account.UpdatedAt,
	}
	s.sessions[tokens.RefreshHash] = storedSession{userID: account.ID, token: tokens}
	return nil
}

func (s *accountStore) UserByEmail(_ context.Context, email string) (user.User, error) {
	for _, account := range s.users {
		if account.Email == email {
			return account, nil
		}
	}
	return user.User{}, authapp.ErrUnauthorized
}

func (s *accountStore) CreateSession(_ context.Context, id uuid.UUID, email, hash string, tokens user.Session) error {
	account := s.users[id]
	if account.Email != email || account.PasswordHash != hash {
		return authapp.ErrUnauthorized
	}
	s.sessions[tokens.RefreshHash] = storedSession{userID: id, token: tokens}
	return nil
}

func (s *accountStore) Rotate(_ context.Context, old user.TokenHash, tokens user.Session) error {
	current, ok := s.sessions[old]
	if !ok {
		return authapp.ErrUnauthorized
	}
	delete(s.sessions, old)
	s.sessions[tokens.RefreshHash] = storedSession{userID: current.userID, token: tokens}
	return nil
}

func (s *accountStore) Revoke(_ context.Context, hash user.TokenHash) error {
	delete(s.sessions, hash)
	return nil
}

func (s *accountStore) Authenticate(_ context.Context, hash user.TokenHash) (uuid.UUID, error) {
	for _, current := range s.sessions {
		if current.token.AccessHash == hash {
			return current.userID, nil
		}
	}
	return uuid.Nil, authapp.ErrUnauthorized
}

func (s *accountStore) FindProfile(_ context.Context, id uuid.UUID) (user.User, error) {
	account, ok := s.users[id]
	if !ok {
		return user.User{}, userapp.ErrNotFound
	}
	return account, nil
}

func (s *accountStore) UpdateProfile(ctx context.Context, id uuid.UUID, username, email *string) (user.User, error) {
	account, err := s.FindProfile(ctx, id)
	if err != nil {
		return user.User{}, err
	}
	if email != nil {
		if other, err := s.UserByEmail(ctx, *email); err == nil && other.ID != id {
			return user.User{}, userapp.ErrEmailTaken
		}
		account.Email = *email
	}
	if username != nil {
		account.Username = *username
	}
	s.users[id] = account
	return account, nil
}

func (s *accountStore) DeleteUser(ctx context.Context, id uuid.UUID) error {
	if _, err := s.FindProfile(ctx, id); err != nil {
		return err
	}
	delete(s.users, id)
	delete(s.settings, id)
	s.revokeSessions(id)
	return nil
}

func (s *accountStore) PasswordHash(ctx context.Context, id uuid.UUID) (string, error) {
	account, err := s.FindProfile(ctx, id)
	return account.PasswordHash, err
}

func (s *accountStore) ReplacePassword(ctx context.Context, id uuid.UUID, oldHash, newHash string) error {
	account, err := s.FindProfile(ctx, id)
	if err != nil {
		return err
	}
	if account.PasswordHash != oldHash {
		return userapp.ErrPasswordChanged
	}
	account.PasswordHash = newHash
	s.users[id] = account
	s.revokeSessions(id)
	return nil
}

func (s *accountStore) revokeSessions(id uuid.UUID) {
	for hash, current := range s.sessions {
		if current.userID == id {
			delete(s.sessions, hash)
		}
	}
}

func (s *accountStore) FindSettings(_ context.Context, id uuid.UUID) (user.UserSettings, error) {
	settings, ok := s.settings[id]
	if !ok {
		return user.UserSettings{}, userapp.ErrNotFound
	}
	return settings, nil
}

func (s *accountStore) UpdateSettings(ctx context.Context, id uuid.UUID, language, timezone *string) (user.UserSettings, error) {
	settings, err := s.FindSettings(ctx, id)
	if err != nil {
		return user.UserSettings{}, err
	}
	if language != nil {
		settings.Language = *language
	}
	if timezone != nil {
		settings.Timezone = *timezone
	}
	s.settings[id] = settings
	return settings, nil
}

type journalStore struct {
	entries          map[uuid.UUID]journal.Entry
	thoughts         map[uuid.UUID]thought.Thought
	createEntryError error
}

func (s *journalStore) WithinEntryCreation(_ context.Context, run func(entryport.EntryWrites) error) error {
	return run(entryport.EntryWrites{
		Create: func(_ context.Context, entry *journal.Entry) error {
			if s.createEntryError != nil {
				return s.createEntryError
			}
			s.entries[entry.ID] = *entry
			return nil
		},
		ScheduleExtraction: func(context.Context, uuid.UUID, uuid.UUID, int) error { return nil },
	})
}

func (s *journalStore) Source(_ context.Context, userID, entryID uuid.UUID) (contract.Source, error) {
	entry, ok := s.entries[entryID]
	if !ok || entry.UserID != userID {
		return contract.Source{}, contract.ErrSourceNotFound
	}
	return contract.Source{Content: entry.Content, Version: entry.Version}, nil
}

func ignoreMutation(context.Context, uuid.UUID) error { return nil }

func (s *journalStore) WithinThoughtWrite(_ context.Context, _ uuid.UUID, run func(thoughtapp.Writes) error) error {
	return run(thoughtapp.Writes{
		Thoughts: s,
		VerifyVersion: func(_ context.Context, userID, entryID uuid.UUID, version int) (bool, error) {
			entry, ok := s.entries[entryID]
			return ok && entry.UserID == userID && entry.Version == version, nil
		},
		InvalidateText: func(context.Context, uuid.UUID, uuid.UUID) error { return nil },
		RefreshGraph:   ignoreMutation,
	})
}

func (s *journalStore) Insert(_ context.Context, value *thought.Thought) error {
	s.thoughts[value.ID] = *value
	return nil
}

func (s *journalStore) Get(_ context.Context, userID, id uuid.UUID) (*thought.Thought, error) {
	value, ok := s.thoughts[id]
	if !ok || value.UserID != userID {
		return nil, domain.ErrNotFound
	}
	return &value, nil
}

func (s *journalStore) ListByEntry(_ context.Context, userID, entryID uuid.UUID) ([]*thought.Thought, error) {
	var matches []*thought.Thought
	for _, value := range s.thoughts {
		if value.UserID == userID && value.EntryID == entryID {
			matches = append(matches, &value)
		}
	}
	return matches, nil
}

func (s *journalStore) Update(ctx context.Context, userID, id uuid.UUID, changes thought.Changes) (*thought.Thought, error) {
	value, err := s.Get(ctx, userID, id)
	if err != nil {
		return nil, err
	}
	if changes.Title != nil {
		value.Title = *changes.Title
	}
	if changes.Content != nil {
		value.Content = *changes.Content
	}
	if changes.Type != nil {
		value.Type = *changes.Type
	}
	if changes.ReviewStatus != nil {
		value.ReviewStatus = *changes.ReviewStatus
	}
	if changes.Importance != nil {
		value.Importance = *changes.Importance
	}
	s.thoughts[id] = *value
	return value, nil
}

func (s *journalStore) Delete(ctx context.Context, userID, id uuid.UUID) error {
	if _, err := s.Get(ctx, userID, id); err != nil {
		return err
	}
	delete(s.thoughts, id)
	return nil
}
