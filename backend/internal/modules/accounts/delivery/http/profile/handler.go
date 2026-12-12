package http

import (
	"errors"
	"net/http"
	"time"

	"github.com/google/uuid"

	application "MindGraph/internal/modules/accounts/application/profile"
	"MindGraph/internal/modules/accounts/domain/entity"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type Handler struct{ service *application.Service }

func NewHandler(service *application.Service) *Handler { return &Handler{service: service} }

func (h *Handler) Register(mux *http.ServeMux) {
	mux.HandleFunc("GET /users/me", h.serve(h.getMe))
	mux.HandleFunc("PATCH /users/me", h.serve(h.updateMe))
	mux.HandleFunc("DELETE /users/me", h.serve(h.deleteMe))
	mux.HandleFunc("PUT /users/me/password", h.serve(h.updatePassword))
	mux.HandleFunc("GET /users/me/settings", h.serve(h.getSettings))
	mux.HandleFunc("PATCH /users/me/settings", h.serve(h.updateSettings))
}

type action func(http.ResponseWriter, *http.Request, uuid.UUID) error

func (h *Handler) serve(fn action) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if h.service == nil {
			http.Error(w, "user service unavailable", http.StatusServiceUnavailable)
			return
		}
		id, ok := middleware.UserIDFromContext(r.Context())
		if !ok {
			http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
			return
		}
		err := fn(w, r, id)
		switch {
		case err == nil:
		case platformhttp.IsBodyTooLarge(err):
			http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
		case errors.Is(err, application.ErrInvalidInput), errors.Is(err, platformhttp.ErrInvalidJSON):
			http.Error(w, application.ErrInvalidInput.Error(), http.StatusBadRequest)
		case errors.Is(err, application.ErrNotFound):
			http.Error(w, err.Error(), http.StatusNotFound)
		case errors.Is(err, application.ErrWrongPassword):
			http.Error(w, err.Error(), http.StatusForbidden)
		case errors.Is(err, application.ErrEmailTaken), errors.Is(err, application.ErrPasswordChanged):
			http.Error(w, err.Error(), http.StatusConflict)
		default:
			http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
		}
	}
}

func (h *Handler) getMe(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	user, err := h.service.Profile(r.Context(), id)
	if err != nil {
		return err
	}
	writeProfile(w, user)
	return nil
}

func (h *Handler) updateMe(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var body struct {
		Username *string `json:"username"`
		Email    *string `json:"email"`
	}
	if err := platformhttp.DecodeJSON(w, r, platformhttp.AccountBodyLimit, &body); err != nil {
		return err
	}
	user, err := h.service.UpdateProfile(r.Context(), id, body.Username, body.Email)
	if err != nil {
		return err
	}
	writeProfile(w, user)
	return nil
}

func (h *Handler) deleteMe(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	if err := h.service.Delete(r.Context(), id); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (h *Handler) updatePassword(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var body struct {
		Current string `json:"current_password"`
		Next    string `json:"new_password"`
	}
	if err := platformhttp.DecodeJSON(w, r, platformhttp.AccountBodyLimit, &body); err != nil {
		return err
	}
	if err := h.service.ChangePassword(r.Context(), id, body.Current, body.Next); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (h *Handler) getSettings(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	settings, err := h.service.Settings(r.Context(), id)
	if err != nil {
		return err
	}
	writeSettings(w, settings)
	return nil
}

func (h *Handler) updateSettings(w http.ResponseWriter, r *http.Request, id uuid.UUID) error {
	var body struct {
		Language *string `json:"language"`
		Timezone *string `json:"timezone"`
	}
	if err := platformhttp.DecodeJSON(w, r, platformhttp.AccountBodyLimit, &body); err != nil {
		return err
	}
	settings, err := h.service.UpdateSettings(r.Context(), id, body.Language, body.Timezone)
	if err != nil {
		return err
	}
	writeSettings(w, settings)
	return nil
}

func writeProfile(w http.ResponseWriter, user entity.User) {
	writeJSON(w, struct {
		ID        uuid.UUID `json:"id"`
		Username  string    `json:"username"`
		Email     string    `json:"email"`
		CreatedAt time.Time `json:"created_at"`
		UpdatedAt time.Time `json:"updated_at"`
	}{user.ID, user.Username, user.Email, user.CreatedAt, user.UpdatedAt})
}

func writeSettings(w http.ResponseWriter, s entity.UserSettings) {
	writeJSON(w, struct {
		UserID    uuid.UUID `json:"user_id"`
		Language  string    `json:"language"`
		Timezone  string    `json:"timezone"`
		CreatedAt time.Time `json:"created_at"`
		UpdatedAt time.Time `json:"updated_at"`
	}{s.UserID, s.Language, s.Timezone, s.CreatedAt, s.UpdatedAt})
}

func writeJSON(w http.ResponseWriter, value any) {
	w.Header().Set(platformhttp.CacheControlHeader, platformhttp.NoStore)
	platformhttp.WriteJSON(w, http.StatusOK, value)
}
