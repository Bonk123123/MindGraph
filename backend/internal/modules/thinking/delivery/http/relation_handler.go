package http

import (
	"errors"
	"net/http"
	"time"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/application/semantics"
	"MindGraph/internal/modules/thinking/domain/semantic"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type RelationHandler struct {
	service *semantics.Relations
}

func NewRelationHandler(service *semantics.Relations) *RelationHandler {
	return &RelationHandler{service: service}
}

func (h *RelationHandler) Register(mux *http.ServeMux) {
	mux.HandleFunc("POST /relations", h.serve(h.CreateRelation))
	mux.HandleFunc("GET /relations/{id}", h.serve(h.GetRelation))
	mux.HandleFunc("PATCH /relations/{id}", h.serve(h.UpdateRelation))
	mux.HandleFunc("DELETE /relations/{id}", h.serve(h.DeleteRelation))
	mux.HandleFunc("GET /thoughts/{id}/relations", h.serve(h.ListThoughtRelations))
}

type relationResponse struct {
	ID         uuid.UUID `json:"id"`
	UserID     uuid.UUID `json:"user_id"`
	SourceID   uuid.UUID `json:"source_id"`
	TargetID   uuid.UUID `json:"target_id"`
	Similarity float64   `json:"similarity"`
	CreatedAt  time.Time `json:"created_at"`
}

func (h *RelationHandler) CreateRelation(w http.ResponseWriter, r *http.Request, userID, _ uuid.UUID) error {
	var body struct {
		SourceID   uuid.UUID `json:"source_id"`
		TargetID   uuid.UUID `json:"target_id"`
		Similarity *float64  `json:"similarity"`
	}
	if err := platformhttp.DecodeJSON(w, r, platformhttp.AccountBodyLimit, &body); err != nil {
		return err
	}
	if body.Similarity == nil {
		return domain.ErrInvalidRelation
	}
	relation, err := h.service.Create(r.Context(), userID, body.SourceID, body.TargetID, *body.Similarity)
	if err != nil {
		return err
	}
	w.Header().Set("Location", "/relations/"+relation.ID.String())
	platformhttp.WriteJSON(w, http.StatusCreated, relationResponse(relation))
	return nil
}

func (h *RelationHandler) GetRelation(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	relation, err := h.service.Get(r.Context(), userID, id)
	if err != nil {
		return err
	}
	platformhttp.WriteJSON(w, http.StatusOK, relationResponse(relation))
	return nil
}

func (h *RelationHandler) UpdateRelation(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	var body struct {
		Similarity *float64 `json:"similarity"`
	}
	if err := platformhttp.DecodeJSON(w, r, platformhttp.AccountBodyLimit, &body); err != nil {
		return err
	}
	if body.Similarity == nil {
		return domain.ErrInvalidRelation
	}
	relation, err := h.service.Update(r.Context(), userID, id, *body.Similarity)
	if err != nil {
		return err
	}
	platformhttp.WriteJSON(w, http.StatusOK, relationResponse(relation))
	return nil
}

func (h *RelationHandler) DeleteRelation(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	if err := h.service.Delete(r.Context(), userID, id); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (h *RelationHandler) ListThoughtRelations(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	relations, err := h.service.ListByThought(r.Context(), userID, id)
	if err != nil {
		return err
	}
	response := make([]relationResponse, len(relations))
	for i, relation := range relations {
		response[i] = relationResponse(relation)
	}
	platformhttp.WriteJSON(w, http.StatusOK, response)
	return nil
}

type relationAction func(http.ResponseWriter, *http.Request, uuid.UUID, uuid.UUID) error

func (h *RelationHandler) serve(action relationAction) http.HandlerFunc {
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
		case errors.Is(err, domain.ErrInvalidRelation), errors.Is(err, platformhttp.ErrInvalidJSON):
			http.Error(w, "invalid relation payload", http.StatusBadRequest)
		case errors.Is(err, domain.ErrNotFound):
			http.Error(w, err.Error(), http.StatusNotFound)
		case errors.Is(err, domain.ErrRelationExists), errors.Is(err, domain.ErrRelationLimit):
			http.Error(w, err.Error(), http.StatusConflict)
		default:
			http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
		}
	}
}
