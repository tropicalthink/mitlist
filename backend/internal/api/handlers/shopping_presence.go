package handlers

import (
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// ShoppingPresenceHandler lets the app say a person is on a shopping trip,
// so their household sees "Sam is shopping now" on those lists.
type ShoppingPresenceHandler struct {
	service *services.ShoppingPresenceService
}

// NewShoppingPresenceHandler creates the handler.
func NewShoppingPresenceHandler(service *services.ShoppingPresenceService) *ShoppingPresenceHandler {
	return &ShoppingPresenceHandler{service: service}
}

// RegisterRoutes mounts PUT and DELETE /shopping/now.
func (h *ShoppingPresenceHandler) RegisterRoutes(r chi.Router) {
	r.Put("/shopping/now", middleware.Hasty(h.Shop))
	r.Delete("/shopping/now", middleware.Hasty(h.Done))
}

// Shop handles PUT /api/v1/shopping/now with {"group_id", "list_ids"}: the
// trip started, or is still going. The app repeats it while the trip is
// open; without it the trip goes stale after sse.ShoppingStaleAfter.
func (h *ShoppingPresenceHandler) Shop(w http.ResponseWriter, r *http.Request) {
	user, ok := h.person(w, r)
	if !ok {
		return
	}
	var req struct {
		GroupID uuid.UUID   `json:"group_id"`
		ListIDs []uuid.UUID `json:"list_ids"`
	}
	if err := decodeJSON(r, &req); err != nil || req.GroupID == uuid.Nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id and list_ids are required"})
		return
	}
	if err := h.service.Shop(r.Context(), user, req.GroupID, req.ListIDs); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// Done handles DELETE /api/v1/shopping/now?group_id=: the trip is over.
func (h *ShoppingPresenceHandler) Done(w http.ResponseWriter, r *http.Request) {
	user, ok := h.person(w, r)
	if !ok {
		return
	}
	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid group_id"})
		return
	}
	if err := h.service.Done(r.Context(), user, groupID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// person is the signed-in person; a shopping trip is a person's, never an
// integration's or a widget's.
func (h *ShoppingPresenceHandler) person(w http.ResponseWriter, r *http.Request) (*models.User, bool) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return nil, false
	}
	if middleware.IsIntegrationCredential(r.Context()) {
		api.RespondError(w, api.ErrPermissionDenied)
		return nil, false
	}
	return user, true
}
