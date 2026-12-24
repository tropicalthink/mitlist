package handlers

import (
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

type PinwallHandler struct {
	service *services.PinwallService
}

func NewPinwallHandler(service *services.PinwallService) *PinwallHandler {
	return &PinwallHandler{service: service}
}

func (h *PinwallHandler) RegisterRoutes(r chi.Router) {
	r.Post("/pinwall/posts", middleware.Hasty(h.CreatePost))
	r.Get("/pinwall/posts", h.ListPosts)
	r.Delete("/pinwall/posts/{id}", middleware.Hasty(h.DeletePost))
	r.Put("/pinwall/posts/{id}", middleware.Hasty(h.UpdatePost))
	r.Put("/pinwall/posts/{id}/position", middleware.Hasty(h.UpdatePostPosition))
}

type createPinwallPostRequest struct {
	GroupID  uuid.UUID `json:"group_id"`
	Content  string    `json:"content"`
	RemindAt *string   `json:"remind_at,omitempty"`
	// The id stays a string: a link the server cannot resolve is dropped,
	// never a reason to refuse the note.
	LinkedEntityType *string `json:"linked_entity_type,omitempty"`
	LinkedEntityID   *string `json:"linked_entity_id,omitempty"`
	// A palette name the app picked as the note was pinned; one the server
	// does not know is dropped, like a link.
	Color string `json:"color,omitempty"`
}

func (h *PinwallHandler) CreatePost(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req createPinwallPostRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	req.Content = strings.TrimSpace(req.Content)

	var remindAt *time.Time
	if req.RemindAt != nil && strings.TrimSpace(*req.RemindAt) != "" {
		parsed, err := time.Parse(time.RFC3339, strings.TrimSpace(*req.RemindAt))
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "remind_at", Message: "invalid RFC3339 timestamp"})
			return
		}
		parsed = parsed.UTC()
		remindAt = &parsed
	}

	var link *models.PinwallLink
	if req.LinkedEntityType != nil && req.LinkedEntityID != nil {
		if id, err := uuid.Parse(*req.LinkedEntityID); err == nil {
			link = &models.PinwallLink{Type: *req.LinkedEntityType, ID: id}
		}
	}

	post, err := h.service.CreatePost(r.Context(), user, req.GroupID, req.Content, req.Color, remindAt, link)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, post)
}

func (h *PinwallHandler) ListPosts(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupIDStr := r.URL.Query().Get("group_id")
	if groupIDStr == "" {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id is required"})
		return
	}
	groupID, err := uuid.Parse(groupIDStr)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	limit, offset := parsePagination(r)
	posts, err := h.service.ListPosts(r.Context(), user, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, posts)
}

func (h *PinwallHandler) DeletePost(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupIDStr := r.URL.Query().Get("group_id")
	if groupIDStr == "" {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id is required"})
		return
	}
	groupID, err := uuid.Parse(groupIDStr)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if err := h.service.DeletePost(r.Context(), user, groupID, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

type updatePinwallPostRequest struct {
	GroupID uuid.UUID `json:"group_id"`
	// Nil fields are left unchanged; an empty-string color/size clears the
	// choice back to the client default.
	Content *string `json:"content,omitempty"`
	Color   *string `json:"color,omitempty"`
	Size    *string `json:"size,omitempty"`
	// RemindAt sets the reminder (RFC 3339), and null or "" clears it.
	// Absent leaves it as it is.
	RemindAt json.RawMessage `json:"remind_at,omitempty"`
}

// reminderEdit reads an edit's remind_at: nil when the edit leaves the
// reminder alone, a clear for null or "", else the time it names.
func (req updatePinwallPostRequest) reminderEdit() (*models.PinwallReminderEdit, error) {
	if len(req.RemindAt) == 0 {
		return nil, nil
	}
	if string(req.RemindAt) == "null" {
		return &models.PinwallReminderEdit{}, nil
	}
	invalid := &api.ValidationError{Field: "remind_at", Message: "invalid RFC3339 timestamp"}
	var raw string
	if err := json.Unmarshal(req.RemindAt, &raw); err != nil {
		return nil, invalid
	}
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return &models.PinwallReminderEdit{}, nil
	}
	at, err := time.Parse(time.RFC3339, raw)
	if err != nil {
		return nil, invalid
	}
	return &models.PinwallReminderEdit{At: &at}, nil
}

func (h *PinwallHandler) UpdatePost(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req updatePinwallPostRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	if req.GroupID == uuid.Nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id is required"})
		return
	}

	reminder, err := req.reminderEdit()
	if err != nil {
		api.RespondError(w, err)
		return
	}

	post, err := h.service.UpdatePost(r.Context(), user, req.GroupID, id, req.Content, req.Color, req.Size, reminder)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, post)
}

type updatePinwallPositionRequest struct {
	GroupID uuid.UUID `json:"group_id"`
	X       float64   `json:"x"`
	Y       float64   `json:"y"`
}

func (h *PinwallHandler) UpdatePostPosition(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}

	var req updatePinwallPositionRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	if req.GroupID == uuid.Nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id is required"})
		return
	}

	post, err := h.service.UpdatePostPosition(r.Context(), user, req.GroupID, id, req.X, req.Y)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, post)
}
