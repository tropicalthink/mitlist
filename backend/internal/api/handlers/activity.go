package handlers

import (
	"net/http"
	"strconv"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// ActivityHandler exposes activity endpoints.
type ActivityHandler struct {
	service *services.ActivityService
}

// NewActivityHandler creates a new ActivityHandler.
func NewActivityHandler(service *services.ActivityService) *ActivityHandler {
	return &ActivityHandler{service: service}
}

// RegisterRoutes mounts activity routes.
func (h *ActivityHandler) RegisterRoutes(r chi.Router) {
	r.Get("/activity", h.ListActivity)
}

func (h *ActivityHandler) ListActivity(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	limit := 10
	if l := r.URL.Query().Get("limit"); l != "" {
		if parsed, err := strconv.Atoi(l); err == nil && parsed > 0 {
			limit = parsed
		}
	}
	limit = min(limit, services.MaxActivityLimit)

	read := services.ActivityRead{
		Limit:   limit,
		Include: models.ParseActivityIncludes(r.URL.Query().Get("include")),
	}
	if b := r.URL.Query().Get("before"); b != "" {
		cursor, err := models.ParseActivityCursor(b)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "before", Message: "invalid cursor"})
			return
		}
		read.Before = &cursor
	}

	page, err := h.service.ListActivity(r.Context(), user, groupID, read)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	body := map[string]any{"events": activityFor(r, page.Events)}
	if page.Next != nil {
		// Where the next page starts: pass it back as before=.
		body["next_before"] = page.Next.String()
	}
	api.RespondJSON(w, http.StatusOK, body)
}
