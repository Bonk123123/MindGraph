package http

import (
	"errors"
	"net/http"
	"time"

	"github.com/google/uuid"

	"MindGraph/internal/modules/clustering/application"
	"MindGraph/internal/modules/clustering/domain"
	"MindGraph/internal/modules/clustering/domain/entity"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type Handler struct {
	service *application.Clusters
}

func NewHandler(service *application.Clusters) *Handler {
	return &Handler{service: service}
}

func (h *Handler) Register(mux *http.ServeMux) {
	mux.HandleFunc("GET /clusters", h.serve(h.list))
	mux.HandleFunc("GET /clusters/{id}", h.serve(h.get))
	mux.HandleFunc("PATCH /clusters/{id}", h.serve(h.update))
	mux.HandleFunc("DELETE /clusters/{id}", h.serve(h.delete))
	mux.HandleFunc("GET /clusters/{id}/thoughts", h.serve(h.listThoughts))
	mux.HandleFunc("DELETE /clusters/{id}/thoughts/{thoughtId}", h.serve(h.removeThought))
}

type clusterResponse struct {
	ID          uuid.UUID `json:"id"`
	UserID      uuid.UUID `json:"user_id"`
	Title       string    `json:"title"`
	Description string    `json:"description"`
	Centroid    []float32 `json:"centroid"`
	Importance  float64   `json:"importance"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
}

type memberResponse struct {
	ClusterID uuid.UUID `json:"cluster_id"`
	ThoughtID uuid.UUID `json:"thought_id"`
	EntryID   uuid.UUID `json:"entry_id"`
	Title     string    `json:"title"`
	Content   string    `json:"content"`
	Type      string    `json:"type"`
	Relevance float64   `json:"relevance"`
	CreatedAt time.Time `json:"created_at"`
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request, userID, _ uuid.UUID) error {
	clusters, err := h.service.List(r.Context(), userID)
	if err != nil {
		return err
	}
	result := make([]clusterResponse, len(clusters))
	for i, cluster := range clusters {
		result[i] = clusterResponse(cluster)
	}
	platformhttp.WriteJSON(w, http.StatusOK, result)
	return nil
}

func (h *Handler) get(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	cluster, err := h.service.Get(r.Context(), userID, id)
	if err != nil {
		return err
	}
	platformhttp.WriteJSON(w, http.StatusOK, clusterResponse(cluster))
	return nil
}

func (h *Handler) update(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	var body struct {
		Title       *string  `json:"title"`
		Description *string  `json:"description"`
		Importance  *float64 `json:"importance"`
	}
	if err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &body); err != nil {
		return err
	}
	cluster, err := h.service.Update(r.Context(), userID, id, entity.Changes(body))
	if err != nil {
		return err
	}
	platformhttp.WriteJSON(w, http.StatusOK, clusterResponse(cluster))
	return nil
}

func (h *Handler) delete(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	if err := h.service.Delete(r.Context(), userID, id); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (h *Handler) listThoughts(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	members, err := h.service.ListMembers(r.Context(), userID, id)
	if err != nil {
		return err
	}
	result := make([]memberResponse, len(members))
	for i, m := range members {
		result[i] = memberResponse{
			ClusterID: m.ClusterID, ThoughtID: m.ThoughtID, EntryID: m.EntryID,
			Title: m.Title, Content: m.Content, Type: m.Type, Relevance: m.Relevance, CreatedAt: m.CreatedAt,
		}
	}
	platformhttp.WriteJSON(w, http.StatusOK, result)
	return nil
}

func (h *Handler) removeThought(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	thoughtID, err := uuid.Parse(r.PathValue("thoughtId"))
	if err != nil || thoughtID == uuid.Nil {
		http.Error(w, "invalid thought id", http.StatusBadRequest)
		return nil
	}
	if err := h.service.RemoveMember(r.Context(), userID, id, thoughtID); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

type action func(http.ResponseWriter, *http.Request, uuid.UUID, uuid.UUID) error

func (h *Handler) serve(action action) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if h.service == nil {
			http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
			return
		}
		userID, ok := middleware.UserIDFromContext(r.Context())
		if !ok {
			http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
			return
		}
		var id uuid.UUID
		if raw := r.PathValue(platformhttp.IDParam); raw != "" {
			parsed, err := uuid.Parse(raw)
			if err != nil || parsed == uuid.Nil {
				http.Error(w, "invalid id", http.StatusBadRequest)
				return
			}
			id = parsed
		}
		switch err := action(w, r, userID, id); {
		case err == nil:
		case platformhttp.IsBodyTooLarge(err):
			http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
		case errors.Is(err, domain.ErrInvalidChanges), errors.Is(err, platformhttp.ErrInvalidJSON):
			http.Error(w, "invalid cluster payload", http.StatusBadRequest)
		case errors.Is(err, domain.ErrNotFound):
			http.Error(w, err.Error(), http.StatusNotFound)
		default:
			http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
		}
	}
}
