package http

import (
	"errors"
	"net/http"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/application/command"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

func RetryRoutes(retry *command.RetryEntry) func(*http.ServeMux) {
	return func(mux *http.ServeMux) {
		mux.HandleFunc("POST /entries/{id}/retry", func(w http.ResponseWriter, r *http.Request) {
			if retry == nil {
				http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
				return
			}
			userID, ok := middleware.UserIDFromContext(r.Context())
			if !ok {
				http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
				return
			}
			id, err := uuid.Parse(r.PathValue(platformhttp.IDParam))
			if err != nil || id == uuid.Nil {
				http.Error(w, "invalid id", http.StatusBadRequest)
				return
			}
			switch err := retry.Execute(r.Context(), userID, id); {
			case err == nil:
				platformhttp.WriteJSON(w, http.StatusAccepted, map[string]string{"status": "pending"})
			case errors.Is(err, command.ErrRetryEntryNotFound):
				http.Error(w, "entry not found", http.StatusNotFound)
			case errors.Is(err, command.ErrEntryNotRetryable):
				http.Error(w, err.Error(), http.StatusConflict)
			default:
				http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
			}
		})
	}
}
