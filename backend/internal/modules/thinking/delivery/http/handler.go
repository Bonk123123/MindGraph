package http

import (
	"errors"
	"net/http"

	"github.com/google/uuid"

	"MindGraph/internal/modules/thinking/application/thoughts"
	"MindGraph/internal/modules/thinking/domain"
	"MindGraph/internal/modules/thinking/domain/entity"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type Handler struct {
	service *thoughts.Service
}

func NewHandler(service *thoughts.Service) *Handler {
	return &Handler{service: service}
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
		id, err := uuid.Parse(r.PathValue(platformhttp.IDParam))
		if err != nil || id == uuid.Nil {
			http.Error(w, "invalid id", http.StatusBadRequest)
			return
		}
		switch err := action(w, r, userID, id); {
		case err == nil:
		case platformhttp.IsBodyTooLarge(err):
			http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
		case errors.Is(err, platformhttp.ErrInvalidJSON), errors.Is(err, domain.ErrInvalidThought):
			http.Error(w, "invalid thought payload", http.StatusBadRequest)
		case errors.Is(err, domain.ErrEntryChanged):
			http.Error(w, "entry version changed", http.StatusConflict)
		case errors.Is(err, domain.ErrNotFound):
			http.Error(w, "not found", http.StatusNotFound)
		default:
			http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
		}
	}
}

func (h *Handler) create(w http.ResponseWriter, r *http.Request, userID, entryID uuid.UUID) error {
	var body createRequest
	if err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &body); err != nil {
		return err
	}
	if body.SourceStart == nil || body.SourceEnd == nil {
		return domain.ErrInvalidThought
	}
	thought, err := h.service.Create(r.Context(), userID, entryID, thoughts.CreateThought{
		Title: body.Title, Content: body.Content, Type: body.Type,
		StartOffset: *body.SourceStart, EndOffset: *body.SourceEnd,
	})
	if err != nil {
		return err
	}
	w.Header().Set(platformhttp.LocationHeader, thoughtsPath+"/"+thought.ID.String())
	platformhttp.WriteJSON(w, http.StatusCreated, responseOf(thought))
	return nil
}

func (h *Handler) get(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	thought, err := h.service.Get(r.Context(), userID, id)
	if err != nil {
		return err
	}
	platformhttp.WriteJSON(w, http.StatusOK, responseOf(thought))
	return nil
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request, userID, entryID uuid.UUID) error {
	thoughts, err := h.service.ListByEntry(r.Context(), userID, entryID)
	if err != nil {
		return err
	}
	result := make([]thoughtResponse, 0, len(thoughts))
	for _, thought := range thoughts {
		result = append(result, responseOf(thought))
	}
	platformhttp.WriteJSON(w, http.StatusOK, result)
	return nil
}

func (h *Handler) update(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	var body updateRequest
	if err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &body); err != nil {
		return err
	}
	thought, err := h.service.Update(r.Context(), userID, id, entity.Changes(body))
	if err != nil {
		return err
	}
	platformhttp.WriteJSON(w, http.StatusOK, responseOf(thought))
	return nil
}

func (h *Handler) delete(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	if err := h.service.Delete(r.Context(), userID, id); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}
