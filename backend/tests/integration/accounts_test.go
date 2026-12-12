package integration

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"MindGraph/internal/bootstrap/api"
)

const initialPassword = "MindGraph-Test-Password1"

type tokensResponse struct {
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	TokenType    string `json:"token_type"`
	ExpiresIn    int    `json:"expires_in"`
}

func TestConcurrentPasswordChangesPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	pool, err := pgxpool.New(t.Context(), dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	handler, err := api.NewAPIHandler(pool)
	if err != nil {
		t.Fatal(err)
	}
	email := uuid.NewString() + "@example.test"
	original := register(t, handler, email)
	profile := decode[profileResponse](t, send(t, handler, http.MethodGet, "/users/me", original.AccessToken, "", http.StatusOK))
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if _, err := pool.Exec(ctx, "DELETE FROM users WHERE id = $1", profile.ID); err != nil {
			t.Error(err)
		}
	})

	type result struct {
		password string
		status   int
	}
	start := make(chan struct{})
	results := make(chan result, 2)
	for _, next := range []string{"MindGraph-Race-Password1", "MindGraph-Race-Password2"} {
		go func() {
			<-start
			body := fmt.Sprintf(`{"current_password":%q,"new_password":%q}`, initialPassword, next)
			req := httptest.NewRequest(http.MethodPut, "/users/me/password", strings.NewReader(body))
			req.Header.Set("Authorization", "Bearer "+original.AccessToken)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			results <- result{next, rec.Code}
		}()
	}
	close(start)
	first, second := <-results, <-results
	if second.status == http.StatusNoContent {
		first, second = second, first
	}
	if first.status != http.StatusNoContent ||
		(second.status != http.StatusConflict && second.status != http.StatusForbidden && second.status != http.StatusUnauthorized) {
		t.Fatalf("expected exactly one password change, got %d and %d", first.status, second.status)
	}
	send(t, handler, http.MethodGet, "/users/me", original.AccessToken, "", http.StatusUnauthorized)
	send(t, handler, http.MethodPost, "/auth/login", "", credentials(email, second.password), http.StatusUnauthorized)
	send(t, handler, http.MethodPost, "/auth/login", "", credentials(email, first.password), http.StatusOK)
}

func register(t *testing.T, api http.Handler, email string) tokensResponse {
	t.Helper()
	res := send(t, api, http.MethodPost, "/auth/register", "", registration(email), http.StatusCreated)
	return readTokens(t, res)
}

func registration(email string) string {
	return fmt.Sprintf(`{"username":" Test User ","email":%q,"password":%q}`, email, initialPassword)
}

func credentials(email, password string) string {
	return fmt.Sprintf(`{"email":%q,"password":%q}`, email, password)
}

func refreshBody(token string) string {
	return fmt.Sprintf(`{"refresh_token":%q}`, token)
}

func readTokens(t *testing.T, res *httptest.ResponseRecorder) tokensResponse {
	t.Helper()
	checkHeader(t, res, "Cache-Control", "no-store")
	got := decode[tokensResponse](t, res)
	if got.AccessToken == "" || got.RefreshToken == "" || got.AccessToken == got.RefreshToken ||
		got.TokenType != "Bearer" || got.ExpiresIn != 900 {
		t.Fatal("invalid tokens response")
	}
	return got
}

func TestSessionLifecycle(t *testing.T) {
	api, _ := newAPI(t)
	const email = "test@example.com"
	registered := register(t, api, " TEST@EXAMPLE.COM ")

	send(t, api, http.MethodPost, "/auth/register", "", registration(email), http.StatusConflict)
	send(t, api, http.MethodPost, "/auth/register", "", registration("invalid"), http.StatusBadRequest)
	send(t, api, http.MethodPost, "/auth/login", "", credentials(email, "Wrong-Password"), http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/login", "", credentials("missing@example.com", initialPassword), http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/login", "", credentials(strings.Repeat("x", 4096), initialPassword), http.StatusRequestEntityTooLarge)
	login := readTokens(t, send(t, api, http.MethodPost, "/auth/login", "", credentials(email, initialPassword), http.StatusOK))
	send(t, api, http.MethodGet, "/users/me", login.AccessToken, "", http.StatusOK)
	send(t, api, http.MethodGet, "/users/me", login.RefreshToken, "", http.StatusUnauthorized)

	send(t, api, http.MethodPost, "/auth/refresh", "", refreshBody(login.AccessToken), http.StatusUnauthorized)
	refreshed := readTokens(t, send(t, api, http.MethodPost, "/auth/refresh", "", refreshBody(login.RefreshToken), http.StatusOK))
	if refreshed.AccessToken == login.AccessToken || refreshed.RefreshToken == login.RefreshToken {
		t.Fatal("refresh must rotate both tokens")
	}
	send(t, api, http.MethodGet, "/users/me", login.AccessToken, "", http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/refresh", "", refreshBody(login.RefreshToken), http.StatusUnauthorized)
	send(t, api, http.MethodGet, "/users/me", refreshed.AccessToken, "", http.StatusOK)

	send(t, api, http.MethodPost, "/auth/logout", "", refreshBody("invalid"), http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/logout", "", refreshBody(refreshed.RefreshToken), http.StatusNoContent)
	send(t, api, http.MethodGet, "/users/me", refreshed.AccessToken, "", http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/refresh", "", refreshBody(refreshed.RefreshToken), http.StatusUnauthorized)
	send(t, api, http.MethodGet, "/users/me", registered.AccessToken, "", http.StatusOK)
}

type profileResponse struct {
	ID           uuid.UUID `json:"id"`
	Username     string    `json:"username"`
	Email        string    `json:"email"`
	CreatedAt    time.Time `json:"created_at"`
	UpdatedAt    time.Time `json:"updated_at"`
	Password     *string   `json:"password"`
	PasswordHash *string   `json:"password_hash"`
}

type settingsResponse struct {
	UserID   uuid.UUID `json:"user_id"`
	Language string    `json:"language"`
	Timezone string    `json:"timezone"`
}

func TestProfileAndSettings(t *testing.T) {
	api, _ := newAPI(t)
	owner := register(t, api, "owner@example.com").AccessToken
	other := register(t, api, "other@example.com").AccessToken

	res := send(t, api, http.MethodGet, "/users/me", owner, "", http.StatusOK)
	checkHeader(t, res, "Cache-Control", "no-store")
	profile := decode[profileResponse](t, res)
	if profile.ID == uuid.Nil || profile.Username != "Test User" || profile.Email != "owner@example.com" ||
		profile.CreatedAt.IsZero() || profile.UpdatedAt.IsZero() || profile.Password != nil || profile.PasswordHash != nil {
		t.Fatal("unexpected profile fields")
	}

	send(t, api, http.MethodPatch, "/users/me", owner, `{}`, http.StatusBadRequest)
	send(t, api, http.MethodPatch, "/users/me", owner, `{"email":"other@example.com"}`, http.StatusConflict)
	res = send(t, api, http.MethodPatch, "/users/me", owner, `{"username":" Updated User "}`, http.StatusOK)
	updated := decode[profileResponse](t, res)
	if updated.ID != profile.ID || updated.Username != "Updated User" || updated.Email != profile.Email {
		t.Fatal("unexpected partial profile update")
	}
	send(t, api, http.MethodPatch, "/users/me", owner, `{"email":" NEW@EXAMPLE.COM "}`, http.StatusOK)
	res = send(t, api, http.MethodGet, "/users/me", owner, "", http.StatusOK)
	updated = decode[profileResponse](t, res)
	if updated.ID != profile.ID || updated.Username != "Updated User" || updated.Email != "new@example.com" {
		t.Fatal("profile update was not persisted")
	}

	res = send(t, api, http.MethodGet, "/users/me/settings", owner, "", http.StatusOK)
	checkHeader(t, res, "Cache-Control", "no-store")
	if got := decode[settingsResponse](t, res); got != (settingsResponse{profile.ID, "en", "UTC"}) {
		t.Fatalf("unexpected default settings: %+v", got)
	}
	send(t, api, http.MethodPatch, "/users/me/settings", owner, `{"timezone":"Invalid/Zone"}`, http.StatusBadRequest)
	send(t, api, http.MethodPatch, "/users/me/settings", owner, `{"language":"ru-RU","unknown":true}`, http.StatusBadRequest)
	res = send(t, api, http.MethodPatch, "/users/me/settings", owner, `{"language":" ru-ru "}`, http.StatusOK)
	if got := decode[settingsResponse](t, res); got != (settingsResponse{profile.ID, "ru-RU", "UTC"}) {
		t.Fatalf("unexpected language update: %+v", got)
	}
	send(t, api, http.MethodPatch, "/users/me/settings", owner, `{"timezone":"Europe/Moscow"}`, http.StatusOK)
	res = send(t, api, http.MethodGet, "/users/me/settings", owner, "", http.StatusOK)
	if got := decode[settingsResponse](t, res); got != (settingsResponse{profile.ID, "ru-RU", "Europe/Moscow"}) {
		t.Fatalf("unexpected persisted settings: %+v", got)
	}
	res = send(t, api, http.MethodGet, "/users/me/settings", other, "", http.StatusOK)
	if got := decode[settingsResponse](t, res); got.UserID == profile.ID || got.Language != "en" || got.Timezone != "UTC" {
		t.Fatalf("another user's settings were affected: %+v", got)
	}
}

func TestChangePasswordAndDeleteAccount(t *testing.T) {
	api, _ := newAPI(t)
	const email = "owner@example.com"
	const nextPassword = "MindGraph-New-Password2"
	original := register(t, api, email)
	res := send(t, api, http.MethodPost, "/auth/login", "", credentials(email, initialPassword), http.StatusOK)
	otherSession := readTokens(t, res)

	send(t, api, http.MethodPut, "/users/me/password", original.AccessToken,
		`{"current_password":"wrong","new_password":"MindGraph-New-Password2"}`, http.StatusForbidden)
	send(t, api, http.MethodPut, "/users/me/password", original.AccessToken,
		`{"current_password":"MindGraph-Test-Password1","new_password":"short"}`, http.StatusBadRequest)
	body := fmt.Sprintf(`{"current_password":%q,"new_password":%q}`, initialPassword, nextPassword)
	send(t, api, http.MethodPut, "/users/me/password", original.AccessToken, body, http.StatusNoContent)
	for _, revoked := range []tokensResponse{original, otherSession} {
		send(t, api, http.MethodGet, "/users/me", revoked.AccessToken, "", http.StatusUnauthorized)
		send(t, api, http.MethodPost, "/auth/refresh", "", refreshBody(revoked.RefreshToken), http.StatusUnauthorized)
	}
	send(t, api, http.MethodPost, "/auth/login", "", credentials(email, initialPassword), http.StatusUnauthorized)
	res = send(t, api, http.MethodPost, "/auth/login", "", credentials(email, nextPassword), http.StatusOK)
	current := readTokens(t, res)
	send(t, api, http.MethodDelete, "/users/me", current.AccessToken, "", http.StatusNoContent)
	send(t, api, http.MethodGet, "/users/me", current.AccessToken, "", http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/refresh", "", refreshBody(current.RefreshToken), http.StatusUnauthorized)
	send(t, api, http.MethodPost, "/auth/login", "", credentials(email, nextPassword), http.StatusUnauthorized)
}
