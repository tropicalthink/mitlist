package handlers

import (
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/services"
)

// MemberClaimHandler serves "That was me" (plans/071, D-83).
type MemberClaimHandler struct {
	service *services.MemberClaimService
}

// NewMemberClaimHandler creates the handler.
func NewMemberClaimHandler(service *services.MemberClaimService) *MemberClaimHandler {
	return &MemberClaimHandler{service: service}
}

// RegisterRoutes mounts the claim routes.
func (h *MemberClaimHandler) RegisterRoutes(r chi.Router) {
	r.Get("/groups/{id}/claims", h.List)
	r.Get("/groups/{id}/members/{user_id}/claim", h.Preview)
	r.Post("/groups/{id}/members/{user_id}/claim", middleware.Hasty(h.Claim))
	r.Delete("/groups/{id}/members/{user_id}/claim", middleware.Hasty(h.Refuse))
	r.Post("/groups/{id}/members/{user_id}/claim/confirm", middleware.Hasty(h.Confirm))
}

// List handles GET /groups/{id}/claims: the household's open claims with what
// the reader may do, and the guests the reader may say were them.
func (h *MemberClaimHandler) List(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}
	claims, err := h.service.ListClaims(r.Context(), user.ID, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, claims)
}

// Preview handles GET /groups/{id}/members/{user_id}/claim: what a merge of
// that guest would move, their balance, and the move-in date kept.
func (h *MemberClaimHandler) Preview(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, guestID, ok := memberPath(w, r)
	if !ok {
		return
	}
	preview, err := h.service.Preview(r.Context(), user.ID, groupID, guestID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, preview)
}

// Claim handles POST /groups/{id}/members/{user_id}/claim: the caller says
// that guest was them. Answers 201 with the claim; 409 not_a_guest,
// seen_recently, already_claimed or claimed_recently.
func (h *MemberClaimHandler) Claim(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, guestID, ok := memberPath(w, r)
	if !ok {
		return
	}
	claim, err := h.service.Claim(r.Context(), user.ID, groupID, guestID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, claim)
}

// Confirm handles POST /groups/{id}/members/{user_id}/claim/confirm: a
// housemate says yes and the guest becomes the claimer (204); 409 not_claimed
// or guest_returned.
func (h *MemberClaimHandler) Confirm(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, guestID, ok := memberPath(w, r)
	if !ok {
		return
	}
	if err := h.service.Confirm(r.Context(), user.ID, groupID, guestID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// Refuse handles DELETE /groups/{id}/members/{user_id}/claim: the claimer
// takes it back, anyone else (the guest included) says it was not them (204);
// 409 not_claimed.
func (h *MemberClaimHandler) Refuse(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, guestID, ok := memberPath(w, r)
	if !ok {
		return
	}
	if err := h.service.Refuse(r.Context(), user.ID, groupID, guestID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
