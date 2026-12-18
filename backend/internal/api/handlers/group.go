package handlers

import (
	"net/http"
	"strings"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// GroupHandler handles group-related HTTP endpoints.
type GroupHandler struct {
	service *services.GroupService
}

// NewGroupHandler creates a new GroupHandler.
func NewGroupHandler(service *services.GroupService) *GroupHandler {
	return &GroupHandler{service: service}
}

// RegisterRoutes mounts all group routes.
func (h *GroupHandler) RegisterRoutes(r chi.Router) {
	r.Post("/groups", h.CreateGroup)
	r.Get("/groups", h.ListGroups)
	r.Get("/groups/{id}", h.GetGroup)
	r.Patch("/groups/{id}", h.UpdateGroup)
	r.Delete("/groups/{id}", h.DeleteGroup)
	r.Get("/groups/{id}/members", h.ListMembers)
	r.Post("/groups/{id}/members", h.InviteMember)
	r.Get("/groups/invites/{code}", h.PreviewInvite)
	r.Post("/groups/join", h.JoinGroup)
	r.Delete("/groups/{id}/members/{user_id}", h.RemoveMember)
	r.Patch("/groups/{id}/members/{user_id}", h.UpdateMemberRole)
	r.Put("/groups/{id}/members/{user_id}/stay", h.SetMemberStay)
	r.Delete("/groups/{id}/members/{user_id}/stay", h.SetMemberStay)
	r.Get("/groups/{id}/pending-claims", h.GetPendingClaims)
	r.Post("/groups/{id}/pending-claims/{claim_id}/approve", h.ApproveClaim)
	r.Post("/groups/{id}/pending-claims/{claim_id}/reject", h.RejectClaim)
}

// RegisterPublicRoutes mounts the group routes a signed-out visitor may call.
func (h *GroupHandler) RegisterPublicRoutes(r chi.Router) {
	r.Get("/invites/{code}/preview", h.PreviewInvitePublic)
}

// The public invite preview is unauthenticated and keyed by a guessable-ish
// code, so it gets its own per-IP budget on top of the global limiter.
const (
	invitePreviewBurst  = 20
	invitePreviewRefill = 20.0 / 60.0 // per second: 20 a minute
)

// PreviewInvitePublic handles GET /api/v1/invites/{code}/preview for someone
// who opened an invite link before having an account (plans/048 stage 7):
// household name, size, whether the code still works, and the inviter's
// first name. A malformed code gets the same 404 as an unknown one.
func (h *GroupHandler) PreviewInvitePublic(w http.ResponseWriter, r *http.Request) {
	if !middleware.CheckLimit(
		"ratelimit:invite-preview:ip:"+middleware.ExtractIP(r),
		invitePreviewBurst, invitePreviewRefill,
	) {
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{"error": "rate limit exceeded"})
		return
	}

	code := strings.TrimSpace(chi.URLParam(r, "code"))
	if len(code) < 4 || len(code) > 64 {
		api.RespondError(w, &api.NotFoundError{Resource: "invite"})
		return
	}

	ctx := services.WithClientIP(r.Context(), middleware.ExtractIP(r))
	preview, err := h.service.PreviewInvitePublic(ctx, code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// The code is a capability; never let a shared proxy cache what it opens.
	w.Header().Set("Cache-Control", "no-store")
	api.RespondJSON(w, http.StatusOK, preview)
}

// CreateGroup handles POST /api/v1/groups.
func (h *GroupHandler) CreateGroup(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req services.CreateGroupInput
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	group, err := h.service.CreateGroup(r.Context(), user.ID, req)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, group)
}

// ListGroups handles GET /api/v1/groups.
func (h *GroupHandler) ListGroups(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	limit, offset := parsePagination(r)
	groups, err := h.service.ListGroups(r.Context(), user.ID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, groups)
}

// GetGroup handles GET /api/v1/groups/{id}.
func (h *GroupHandler) GetGroup(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	group, err := h.service.GetGroup(r.Context(), user.ID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, group)
}

// UpdateGroup handles PATCH /api/v1/groups/{id}.
func (h *GroupHandler) UpdateGroup(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req services.UpdateGroupInput
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	group, err := h.service.UpdateGroup(r.Context(), user.ID, id, req)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, group)
}

// DeleteGroup handles DELETE /api/v1/groups/{id}.
func (h *GroupHandler) DeleteGroup(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	if err := h.service.DeleteGroup(r.Context(), user.ID, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// InviteMember handles POST /api/v1/groups/{id}/members.
func (h *GroupHandler) InviteMember(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	var req struct {
		Role string `json:"role"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	invite, err := h.service.InviteMember(r.Context(), user.ID, id, req.Role)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, invite)
}

// ListMembers handles GET /api/v1/groups/{id}/members.
func (h *GroupHandler) ListMembers(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	includeFormer := r.URL.Query().Get("include_former") == "true"
	members, err := h.service.ListMemberProfiles(r.Context(), user.ID, id, includeFormer)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, members)
}

// PreviewInvite handles GET /api/v1/groups/invites/{code}. It describes the
// household behind an invite code without joining it.
func (h *GroupHandler) PreviewInvite(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	code := strings.TrimSpace(chi.URLParam(r, "code"))
	if len(code) < 4 {
		api.RespondError(w, &api.ValidationError{Field: "code", Message: "invalid invite code"})
		return
	}

	ctx := services.WithClientIP(r.Context(), middleware.ExtractIP(r))
	preview, err := h.service.PreviewInvite(ctx, user.ID, code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// An invite code is a capability; never let a shared proxy cache the
	// household it points at.
	w.Header().Set("Cache-Control", "no-store")
	api.RespondJSON(w, http.StatusOK, preview)
}

// JoinGroup handles POST /api/v1/groups/join.
func (h *GroupHandler) JoinGroup(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		Code string `json:"code"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	ctx := services.WithClientIP(r.Context(), middleware.ExtractIP(r))
	group, err := h.service.JoinGroup(ctx, user.ID, req.Code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// The household's newest open list, so the app opens the person
	// straight into it (D-79: an invitee lands in the list that was
	// shared). Best-effort: without it the app reads the lists.
	answer := joinAnswer{Group: group}
	if listID, err := h.service.NewestOpenListID(ctx, user.ID, group.ID); err == nil {
		answer.OpenListID = listID
	}
	api.RespondJSON(w, http.StatusOK, answer)
}

// joinAnswer is POST /groups/join's answer: the household, and the id of
// its newest list that is not archived (omitted when it has none).
type joinAnswer struct {
	*models.Group
	OpenListID *uuid.UUID `json:"open_list_id,omitempty"`
}

// RemoveMember handles DELETE /api/v1/groups/{id}/members/{user_id}.
func (h *GroupHandler) RemoveMember(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	targetUserID, err := uuid.Parse(chi.URLParam(r, "user_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "user_id", Message: "invalid UUID"})
		return
	}

	if err := h.service.RemoveMember(r.Context(), user.ID, groupID, targetUserID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// UpdateMemberRole handles PATCH /api/v1/groups/{id}/members/{user_id}.
func (h *GroupHandler) UpdateMemberRole(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	targetUserID, err := uuid.Parse(chi.URLParam(r, "user_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "user_id", Message: "invalid UUID"})
		return
	}

	var req struct {
		Role string `json:"role"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if err := h.service.UpdateMemberRole(r.Context(), user.ID, groupID, targetUserID, req.Role); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// SetMemberStay handles PUT /api/v1/groups/{id}/members/{user_id}/stay
// ({"leaves_on": "YYYY-MM-DD"}: the member's last day) and DELETE on the same
// path (they stay). Answers {"user_id", "leaves_on"}, leaves_on null when
// cleared.
func (h *GroupHandler) SetMemberStay(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}
	targetUserID, err := uuid.Parse(chi.URLParam(r, "user_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "user_id", Message: "invalid UUID"})
		return
	}
	var leavesOn *string
	if r.Method == http.MethodPut {
		var req struct {
			LeavesOn string `json:"leaves_on"`
		}
		if err := decodeJSON(r, &req); err != nil {
			api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
			return
		}
		leavesOn = &req.LeavesOn
	}
	saved, err := h.service.SetMemberStay(r.Context(), user.ID, groupID, targetUserID, leavesOn)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, map[string]any{"user_id": targetUserID, "leaves_on": saved})
}

// GetPendingClaims handles GET /api/v1/groups/{id}/pending-claims.
func (h *GroupHandler) GetPendingClaims(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	claims, err := h.service.GetPendingClaims(r.Context(), user.ID, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, claims)
}

// ApproveClaim handles POST /api/v1/groups/{id}/pending-claims/{claim_id}/approve.
func (h *GroupHandler) ApproveClaim(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	claimID, err := uuid.Parse(chi.URLParam(r, "claim_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "claim_id", Message: "invalid UUID"})
		return
	}

	if err := h.service.ApproveClaim(r.Context(), user.ID, groupID, claimID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// RejectClaim handles POST /api/v1/groups/{id}/pending-claims/{claim_id}/reject.
func (h *GroupHandler) RejectClaim(w http.ResponseWriter, r *http.Request) {
	user, ok := api.UserFromContext(r.Context())
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid UUID"})
		return
	}

	claimID, err := uuid.Parse(chi.URLParam(r, "claim_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "claim_id", Message: "invalid UUID"})
		return
	}

	if err := h.service.RejectClaim(r.Context(), user.ID, groupID, claimID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
