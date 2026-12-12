package http

import (
	"context"
	"errors"
	"net/http"

	"github.com/google/uuid"

	"MindGraph/internal/modules/graph/application"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type Graphs interface {
	Get(ctx context.Context, userID uuid.UUID) (application.Graph, error)
	UpdatePositions(context.Context, uuid.UUID, []application.PositionUpdate) (application.Graph, error)
}

type Handler struct {
	graphs Graphs
}

func NewHandler(graphs Graphs) *Handler {
	return &Handler{graphs: graphs}
}

func (h *Handler) Register(mux *http.ServeMux) {
	mux.HandleFunc("GET /graph", h.GetGraph)
	mux.HandleFunc("PUT /graph/positions", h.UpdateGraphPositions)
}

func (h *Handler) GetGraph(w http.ResponseWriter, r *http.Request) {
	if h.graphs == nil {
		http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
		return
	}
	userID, ok := middleware.UserIDFromContext(r.Context())
	if !ok {
		http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
		return
	}
	graph, err := h.graphs.Get(r.Context(), userID)
	if err != nil {
		http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
		return
	}
	platformhttp.WriteJSON(w, http.StatusOK, responseOf(graph))
}

func (h *Handler) UpdateGraphPositions(w http.ResponseWriter, r *http.Request) {
	if h.graphs == nil {
		http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
		return
	}
	userID, ok := middleware.UserIDFromContext(r.Context())
	if !ok {
		http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
		return
	}
	var body struct {
		Positions []struct {
			ID     uuid.UUID `json:"id"`
			X      *float64  `json:"x"`
			Y      *float64  `json:"y"`
			Pinned *bool     `json:"pinned"`
		} `json:"positions"`
	}
	err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &body)
	if platformhttp.IsBodyTooLarge(err) {
		http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
		return
	}
	if err != nil || len(body.Positions) == 0 || len(body.Positions) > 1000 {
		http.Error(w, application.ErrInvalidPositions.Error(), http.StatusBadRequest)
		return
	}
	updates := make([]application.PositionUpdate, 0, len(body.Positions))
	for _, item := range body.Positions {
		update := application.PositionUpdate{ID: item.ID, Pinned: item.Pinned == nil || *item.Pinned}
		if (item.X == nil) != (item.Y == nil) {
			http.Error(w, application.ErrInvalidPositions.Error(), http.StatusBadRequest)
			return
		}
		if item.X != nil {
			update.Position = &application.Position{X: *item.X, Y: *item.Y}
		}
		updates = append(updates, update)
	}
	graph, err := h.graphs.UpdatePositions(r.Context(), userID, updates)
	switch {
	case err == nil:
		platformhttp.WriteJSON(w, http.StatusOK, responseOf(graph))
	case errors.Is(err, application.ErrInvalidPositions):
		http.Error(w, err.Error(), http.StatusBadRequest)
	case errors.Is(err, application.ErrNodeNotFound):
		http.Error(w, err.Error(), http.StatusNotFound)
	default:
		http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
	}
}
