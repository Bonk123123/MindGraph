package http

import (
	"errors"
	"net/http"

	"MindGraph/internal/modules/thinking/application/semantics"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type searchResult struct {
	Thought    thoughtResponse `json:"thought"`
	Similarity *float64        `json:"similarity"`
}

func SearchRoutes(search *semantics.Search) func(*http.ServeMux) {
	return func(mux *http.ServeMux) {
		mux.HandleFunc("POST /search", func(w http.ResponseWriter, r *http.Request) {
			if search == nil {
				http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
				return
			}
			userID, ok := middleware.UserIDFromContext(r.Context())
			if !ok {
				http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
				return
			}
			var body struct {
				Query string `json:"query"`
				Mode  string `json:"mode"`
				Limit *int   `json:"limit"`
			}
			err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &body)
			if platformhttp.IsBodyTooLarge(err) {
				http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
				return
			}
			if err != nil {
				http.Error(w, semantics.ErrInvalidSearch.Error(), http.StatusBadRequest)
				return
			}
			if body.Mode == "" {
				body.Mode = "hybrid"
			}
			limit := 20
			if body.Limit != nil {
				limit = *body.Limit
			}
			hits, err := search.Execute(r.Context(), userID, body.Query, body.Mode, limit)
			switch {
			case err == nil:
				out := make([]searchResult, 0, len(hits))
				for _, hit := range hits {
					out = append(out, searchResult{Thought: responseOf(hit.Thought), Similarity: hit.Similarity})
				}
				platformhttp.WriteJSON(w, http.StatusOK, out)
			case errors.Is(err, semantics.ErrInvalidSearch):
				http.Error(w, err.Error(), http.StatusBadRequest)
			case errors.Is(err, semantics.ErrSearchEmbedding):
				http.Error(w, semantics.ErrSearchEmbedding.Error(), http.StatusBadGateway)
			default:
				http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
			}
		})
	}
}
