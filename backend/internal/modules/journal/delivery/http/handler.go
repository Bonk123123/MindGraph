package http

import (
	"errors"
	"net/http"
	"strconv"

	"github.com/google/uuid"

	"MindGraph/internal/modules/journal/application/command"
	"MindGraph/internal/modules/journal/delivery/http/dto"
	"MindGraph/internal/modules/journal/domain/entity"
	platformhttp "MindGraph/internal/platform/http"
	"MindGraph/internal/platform/http/middleware"
)

type EntryHandler struct {
	createEntry *command.CreateEntryHandler
	entries     *command.Entries
}

func NewEntryHandler(createEntry *command.CreateEntryHandler, entries *command.Entries) *EntryHandler {
	return &EntryHandler{createEntry: createEntry, entries: entries}
}

func (h *EntryHandler) Create(
	w http.ResponseWriter,
	r *http.Request,
) {
	if h.createEntry == nil {
		http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
		return
	}
	ctx := r.Context()

	userID, ok := middleware.UserIDFromContext(ctx)
	if !ok {
		http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
		return
	}

	var req dto.CreateEntryRequest
	if err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &req); err != nil {
		writeCreateBodyError(w, err)
		return
	}

	entry, err := h.createEntry.Execute(
		ctx,
		command.CreateEntryCommand{
			UserID:  userID,
			Content: req.Content,
		},
	)

	if err != nil {
		switch {
		case errors.Is(err, entity.ErrEmptyContent),
			errors.Is(err, entity.ErrContentTooLong),
			errors.Is(err, entity.ErrInvalidContent):
			http.Error(w, err.Error(), http.StatusBadRequest)

		default:
			http.Error(
				w,
				platformhttp.InternalError,
				http.StatusInternalServerError,
			)
		}

		return
	}

	response := responseOf(entry)
	w.Header().Set(platformhttp.LocationHeader, entriesPath+"/"+response.ID)
	platformhttp.WriteJSON(w, http.StatusCreated, response)
}

func responseOf(entry *entity.Entry) dto.EntryResponse {
	return dto.EntryResponse{
		ID:        entry.ID.String(),
		Content:   entry.Content,
		Status:    string(entry.Status),
		Version:   entry.Version,
		CreatedAt: entry.CreatedAt,
		UpdatedAt: entry.UpdatedAt,
	}

}

func writeCreateBodyError(w http.ResponseWriter, err error) {
	if platformhttp.IsBodyTooLarge(err) {
		http.Error(w, platformhttp.BodyTooLarge, http.StatusRequestEntityTooLarge)
		return
	}
	http.Error(w, "invalid body", http.StatusBadRequest)
}

type entryAction func(http.ResponseWriter, *http.Request, uuid.UUID, uuid.UUID) error

func (h *EntryHandler) serve(withID bool, action entryAction) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if h.entries == nil {
			http.Error(w, platformhttp.ServiceUnavailable, http.StatusServiceUnavailable)
			return
		}
		userID, ok := middleware.UserIDFromContext(r.Context())
		if !ok {
			http.Error(w, platformhttp.Unauthorized, http.StatusUnauthorized)
			return
		}
		var id uuid.UUID
		if withID {
			var err error
			id, err = uuid.Parse(r.PathValue(platformhttp.IDParam))
			if err != nil || id == uuid.Nil {
				http.Error(w, "invalid id", http.StatusBadRequest)
				return
			}
		}
		switch err := action(w, r, userID, id); {
		case err == nil:
		case errors.Is(err, entity.ErrNotFound):
			http.Error(w, "entry not found", http.StatusNotFound)
		case errors.Is(err, entity.ErrEmptyContent), errors.Is(err, entity.ErrContentTooLong), errors.Is(err, entity.ErrInvalidContent):
			http.Error(w, err.Error(), http.StatusBadRequest)
		default:
			http.Error(w, platformhttp.InternalError, http.StatusInternalServerError)
		}
	}
}

func (h *EntryHandler) list(w http.ResponseWriter, r *http.Request, userID, _ uuid.UUID) error {
	query := r.URL.Query()
	limit, offset := 50, 0
	var err error
	if query.Has("limit") {
		limit, err = strconv.Atoi(query.Get("limit"))
		if err != nil || limit < 1 || limit > 100 {
			http.Error(w, "limit must be between 1 and 100", http.StatusBadRequest)
			return nil
		}
	}
	if query.Has("offset") {
		offset, err = strconv.Atoi(query.Get("offset"))
		if err != nil || offset < 0 {
			http.Error(w, "offset must be non-negative", http.StatusBadRequest)
			return nil
		}
	}
	entries, err := h.entries.List(r.Context(), userID, limit, offset)
	if err != nil {
		return err
	}
	result := make([]dto.EntryResponse, 0, len(entries))
	for _, entry := range entries {
		result = append(result, responseOf(entry))
	}
	platformhttp.WriteJSON(w, http.StatusOK, result)
	return nil
}

func (h *EntryHandler) get(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	entry, err := h.entries.GetByID(r.Context(), userID, id)
	if err == nil {
		platformhttp.WriteJSON(w, http.StatusOK, responseOf(entry))
	}
	return err
}

func (h *EntryHandler) update(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	var body dto.CreateEntryRequest
	if err := platformhttp.DecodeJSON(w, r, platformhttp.DocumentBodyLimit, &body); err != nil {
		writeCreateBodyError(w, err)
		return nil
	}
	entry, err := h.entries.Update(r.Context(), userID, id, body.Content)
	if err == nil {
		platformhttp.WriteJSON(w, http.StatusOK, responseOf(entry))
	}
	return err
}

func (h *EntryHandler) delete(w http.ResponseWriter, r *http.Request, userID, id uuid.UUID) error {
	if err := h.entries.Delete(r.Context(), userID, id); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}
