package http

import (
	"errors"
	"net/http"
	"strings"

	application "MindGraph/internal/modules/accounts/application/sessions"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type Handler struct{ service *application.Service }

func NewHandler(service *application.Service) *Handler { return &Handler{service: service} }

func (h *Handler) Register(mux *http.ServeMux) {
	mux.HandleFunc("POST /auth/register", h.register)
	mux.HandleFunc("POST /auth/login", h.login)
	mux.HandleFunc("POST /auth/refresh", h.refresh)
	mux.HandleFunc("POST /auth/logout", h.logout)
}

type credentials struct {
	Username string `json:"username"`
	Email    string `json:"email"`
	Password string `json:"password"`
}

type refreshRequest struct {
	RefreshToken string `json:"refresh_token"`
}

func (h *Handler) register(w http.ResponseWriter, r *http.Request) {
	var body credentials
	if !h.decode(w, r, &body) {
		return
	}
	tokens, err := h.service.Register(r.Context(), body.Username, body.Email, body.Password)
	writeTokens(w, http.StatusCreated, tokens, err)
}

func (h *Handler) login(w http.ResponseWriter, r *http.Request) {
	var body credentials
	if !h.decode(w, r, &body) {
		return
	}
	tokens, err := h.service.Login(r.Context(), body.Email, body.Password)
	writeTokens(w, http.StatusOK, tokens, err)
}

func (h *Handler) refresh(w http.ResponseWriter, r *http.Request) {
	var body refreshRequest
	if !h.decode(w, r, &body) {
		return
	}
	tokens, err := h.service.Refresh(r.Context(), body.RefreshToken)
	writeTokens(w, http.StatusOK, tokens, err)
}

func (h *Handler) logout(w http.ResponseWriter, r *http.Request) {
	var body refreshRequest
	if !h.decode(w, r, &body) {
		return
	}
	if err := h.service.Logout(r.Context(), body.RefreshToken); err != nil {
		writeError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (h *Handler) decode(w http.ResponseWriter, r *http.Request, value any) bool {
	if h.service == nil {
		http.Error(w, "authentication unavailable", http.StatusServiceUnavailable)
		return false
	}
	err := platformhttp.DecodeJSON(w, r, platformhttp.AccountBodyLimit, value)
	if err == nil {
		return true
	}
	if platformhttp.IsBodyTooLarge(err) {
		http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
		return false
	}
	http.Error(w, err.Error(), http.StatusBadRequest)
	return false
}

func (h *Handler) RequireAccess(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if h.service == nil {
			next.ServeHTTP(w, r)
			return
		}
		scheme, token, ok := strings.Cut(r.Header.Get(authorizationHeader), " ")
		if !ok || !strings.EqualFold(scheme, application.BearerToken) {
			writeError(w, application.ErrUnauthorized)
			return
		}
		user, err := h.service.Authenticate(r.Context(), token)
		if err != nil {
			writeError(w, err)
			return
		}
		next.ServeHTTP(w, r.WithContext(middleware.WithUserID(r.Context(), user)))
	})
}

func writeTokens(w http.ResponseWriter, status int, tokens application.Tokens, err error) {
	if err != nil {
		writeError(w, err)
		return
	}
	w.Header().Set(platformhttp.CacheControlHeader, platformhttp.NoStore)
	platformhttp.WriteJSON(w, status, tokenResponse(tokens))
}

func writeError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, application.ErrInvalidInput):
		http.Error(w, err.Error(), http.StatusBadRequest)
	case errors.Is(err, application.ErrEmailTaken):
		http.Error(w, err.Error(), http.StatusConflict)
	case errors.Is(err, application.ErrUnauthorized):
		w.Header().Set(authenticateHeader, application.BearerToken)
		http.Error(w, err.Error(), http.StatusUnauthorized)
	default:
		http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
	}
}
