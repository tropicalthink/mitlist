package handlers

import (
	"context"
	"errors"
	"fmt"
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

type listFollowStore interface {
	RecordOpened(ctx context.Context, listID, userID uuid.UUID) error
	Get(ctx context.Context, listID, userID uuid.UUID) (repositories.ListFollow, error)
	SetNotify(ctx context.Context, listID, userID uuid.UUID, notify bool) error
}

// ListFollowHandler serves a list's "Notify me" in big households (plans/067,
// D-59): past models.BigHouseholdMembers members a list's digests reach only
// the members who follow it.
type ListFollowHandler struct {
	store listFollowStore
}

// NewListFollowHandler creates a ListFollowHandler.
func NewListFollowHandler(store listFollowStore) *ListFollowHandler {
	return &ListFollowHandler{store: store}
}

func (h *ListFollowHandler) RegisterRoutes(r chi.Router) {
	r.Post("/lists/{id}/notifications/opened", middleware.Hasty(h.Opened))
	r.Put("/lists/{id}/notifications/follow", middleware.Hasty(h.Put))
}

type listFollowResponse struct {
	Notify bool `json:"notify"`
	// BigHousehold is true past models.BigHouseholdMembers members, the only
	// households where the setting changes anything; the app shows it there.
	BigHousehold bool `json:"big_household"`
}

type listFollowRequest struct {
	Notify *bool `json:"notify"`
}

// Opened handles POST /lists/{id}/notifications/opened: the app says the
// caller opened the list, which follows it unless they chose otherwise, and
// gets back their "Notify me" for it.
func (h *ListFollowHandler) Opened(w http.ResponseWriter, r *http.Request) {
	userID, listID, ok := listFollowArgs(w, r)
	if !ok {
		return
	}
	if err := h.store.RecordOpened(r.Context(), listID, userID); err != nil {
		respondListFollowError(w, err)
		return
	}
	h.respond(w, r, listID, userID)
}

// Put handles PUT /lists/{id}/notifications/follow {"notify": bool}.
func (h *ListFollowHandler) Put(w http.ResponseWriter, r *http.Request) {
	userID, listID, ok := listFollowArgs(w, r)
	if !ok {
		return
	}
	var req listFollowRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	if req.Notify == nil {
		api.RespondError(w, &api.ValidationError{Field: "notify", Message: "notify is required"})
		return
	}
	if err := h.store.SetNotify(r.Context(), listID, userID, *req.Notify); err != nil {
		respondListFollowError(w, err)
		return
	}
	h.respond(w, r, listID, userID)
}

func (h *ListFollowHandler) respond(w http.ResponseWriter, r *http.Request, listID, userID uuid.UUID) {
	f, err := h.store.Get(r.Context(), listID, userID)
	if err != nil {
		respondListFollowError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, listFollowResponse{Notify: f.Notify, BigHousehold: f.Members > models.BigHouseholdMembers})
}

func listFollowArgs(w http.ResponseWriter, r *http.Request) (uuid.UUID, uuid.UUID, bool) {
	// The reader's own setting: an integration or widget credential has no
	// say in it.
	if middleware.IsIntegrationCredential(r.Context()) {
		api.RespondError(w, fmt.Errorf("a list's notify setting needs an interactive session: %w", api.ErrPermissionDenied))
		return uuid.Nil, uuid.Nil, false
	}
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return uuid.Nil, uuid.Nil, false
	}
	listID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return uuid.Nil, uuid.Nil, false
	}
	return userID, listID, true
}

func respondListFollowError(w http.ResponseWriter, err error) {
	if errors.Is(err, repositories.ErrListNotVisible) {
		api.RespondError(w, &api.NotFoundError{Resource: "list"})
		return
	}
	api.RespondError(w, err)
}
