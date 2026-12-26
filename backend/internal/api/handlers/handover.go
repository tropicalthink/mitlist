package handlers

import (
	"errors"
	"net/http"

	"github.com/go-chi/chi/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/services"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
)

// SetHandover adds the routes that let someone go on as themselves on another
// device (services.HandoverService); nil leaves them out.
func (h *AuthHandler) SetHandover(s *services.HandoverService) { h.handover = s }

type handoverReq struct {
	Code string `json:"code"`
	// RememberMe: see loginReq.
	RememberMe bool `json:"remember_me"`
}

func (h *AuthHandler) registerHandover(r chi.Router) {
	if h.handover == nil {
		return
	}
	r.Post("/handover/look", h.LookAtHandover)
	r.Post("/handover/take", h.TakeHandover)
}

func (h *AuthHandler) registerOwnHandover(r chi.Router) {
	if h.handover == nil {
		return
	}
	r.Post("/handover", h.OpenHandover)
	r.Post("/handover/taken", h.HandoverTaken)
	r.Post("/sign-out-others", h.SignOutOthers)
}

// OpenHandover handles POST /auth/handover: a code that signs the caller in on
// another device, once, within ten minutes. The app shows it, and as the link
// {web app}/join/{code}.
func (h *AuthHandler) OpenHandover(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	code, until, err := h.handover.Open(r.Context(), userID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	api.RespondJSON(w, http.StatusCreated, map[string]any{"code": code, "expires_at": until})
}

func readHandover(w http.ResponseWriter, r *http.Request) (req handoverReq, _ *http.Request, ok bool) {
	if err := decodeJSON(r, &req); err != nil || req.Code == "" {
		api.RespondError(w, &api.ValidationError{Field: "code", Message: "a code is required"})
		return req, r, false
	}
	w.Header().Set("Cache-Control", "no-store")
	return req, r.WithContext(services.WithClientIP(r.Context(), middleware.LimitAddress(r))), true
}

// LookAtHandover handles POST /auth/handover/look: whose code it is, so the
// other device can ask "Go on as Sam?" before anything happens. A POST, as
// the code signs someone in and has no business in an address.
func (h *AuthHandler) LookAtHandover(w http.ResponseWriter, r *http.Request) {
	req, r, ok := readHandover(w, r)
	if !ok {
		return
	}
	view, err := h.handover.Look(r.Context(), req.Code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, view)
}

// TakeHandover handles POST /auth/handover/take: the code is spent and its
// person signed in here.
func (h *AuthHandler) TakeHandover(w http.ResponseWriter, r *http.Request) {
	req, r, ok := readHandover(w, r)
	if !ok {
		return
	}
	user, access, refresh, err := h.handover.Take(r.Context(), req.Code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if req.RememberMe {
		if refresh, err = h.jwtService.RememberRefreshToken(refresh); err != nil {
			api.RespondError(w, err)
			return
		}
	}
	tokenResponseUntil(w, r, http.StatusOK, user, access, refresh, h.rememberedUntil(refresh))
}

// HandoverTaken handles POST /auth/handover/taken: whether the caller's code
// was used, for the page that shows it.
func (h *AuthHandler) HandoverTaken(w http.ResponseWriter, r *http.Request) {
	req, r, ok := readHandover(w, r)
	if !ok {
		return
	}
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	taken, err := h.handover.Taken(r.Context(), userID, req.Code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, map[string]bool{"taken": taken})
}

// SignOutOthers handles POST /auth/sign-out-others: every session of the
// caller ends but the one whose refresh token comes along (a browser's comes
// as its cookie). Access tokens made before count no more either, so the
// caller's own app refreshes once.
func (h *AuthHandler) SignOutOthers(w http.ResponseWriter, r *http.Request) {
	var req refreshReq
	if err := decodeOptionalJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	err = h.handover.SignOutOthers(r.Context(), userID, refreshCredential(r, req.RefreshToken))
	if errors.Is(err, jwtservice.ErrInvalidToken) {
		err = &api.ValidationError{Field: "refresh_token", Message: "this device's own session is required"}
	}
	if err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
