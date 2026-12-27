package handlers

import (
	"crypto/rand"
	"encoding/base64"
	"fmt"
	"net/http"
	"net/url"
	"strings"

	"github.com/google/uuid"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
	oauthclient "github.com/mitlist-app/mitlist/internal/services/oauth"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// OAuthHandler handles OAuth initiation and callback endpoints.
type OAuthHandler struct {
	service      *services.OAuthService
	googleClient *oauthclient.GoogleClient
	appleClient  *oauthclient.AppleClient
	frontendURL  string
	serverStatus bool
	passwordAuth bool
	guestAuth    bool
	guestStart   bool
	emailOn      bool
	emailDown    func() bool
	signup       *services.SignupPolicy
	// sessions keeps a web session that asked to be remembered (see
	// respondSession); nil leaves every OAuth session ending with the browser.
	sessions *jwtservice.Service
}

// WithSignupInvite puts the invite code a sign-in started with (its cookie)
// on the request, where a first sign-in that creates an account reads it.
// Mount it on the provider callbacks.
func (h *OAuthHandler) WithSignupInvite(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if cookie, err := r.Cookie(oauthInviteCookieName); err == nil && cookie.Value != "" {
			ctx := services.WithSignupInvite(r.Context(), cookie.Value)
			r = r.WithContext(services.WithClientIP(ctx, middleware.LimitAddress(r)))
		}
		next.ServeHTTP(w, r)
	})
}

// SetSessionKeeper lets OAuth sign-ins honour the web's Remember me.
func (h *OAuthHandler) SetSessionKeeper(sessions *jwtservice.Service) { h.sessions = sessions }

const (
	oauthStateCookieName    = "oauth_state"
	oauthRedirectCookieName = "oauth_redirect_uri"
	oauthPKCECookieName     = "oauth_pkce_verifier"
	// oauthLinkCookieName carries a guest's one-time link token through the
	// provider round-trip; its presence turns a sign-in into an upgrade.
	oauthLinkCookieName = "oauth_link"
	// oauthAppStateCookieName carries the app's own state through the
	// round-trip and back to it, so the app can tell its callback from one
	// someone else sent it.
	oauthAppStateCookieName = "oauth_app_state"
	// oauthInviteCookieName carries the household invite code a person
	// started a sign-in with, for an invite-only server (SIGNUP_MODE=invite)
	// to let a first sign-in create their account.
	oauthInviteCookieName = "oauth_invite"
)

// SetSignupPolicy gives the handler the server's own policy, which knows
// whether anyone has an account yet (SignupPolicy.ModeNow).
func (h *OAuthHandler) SetSignupPolicy(p *services.SignupPolicy) { h.signup = p }

// SetEmailDown tells the handler how to learn that no email can go out now.
func (h *OAuthHandler) SetEmailDown(down func() bool) { h.emailDown = down }

// apiLevel goes up by one with each release whose app needs something of the
// server that an older server does not have. An app that knows a higher
// level tells its user the server is behind; one that knows a lower level
// says the app is (frontend/lib/config/api_level.dart holds the same number).
const apiLevel = 1

// NewOAuthHandler creates a new OAuthHandler.
func NewOAuthHandler(cfg *config.Config, service *services.OAuthService) *OAuthHandler {
	return &OAuthHandler{
		service:      service,
		googleClient: oauthclient.NewGoogleClient(cfg),
		appleClient:  oauthclient.NewAppleClient(cfg),
		frontendURL:  cfg.FrontendURL,
		serverStatus: cfg.ServerStatus,
		passwordAuth: cfg.PasswordAuthEnabled,
		guestAuth:    cfg.GuestAuthEnabled,
		guestStart:   cfg.GuestStartOn(),
		emailOn:      cfg.EmailConfigured(),
		signup:       services.NewSignupPolicy(cfg.SignupMode, nil, nil),
	}
}

// GetProviders reports which sign-in methods the server offers, so clients
// can hide buttons and forms that would dead-end. "password" covers the whole
// email + password surface: login, registration, reset and change-password.
// "guest" is whether new guest accounts can be created; a missing key on an
// older server means the client should assume they cannot.
// "password_reset" is whether a forgotten password can be reset by emailed
// code: false where passwords are off or the server has no email provider
// (sign-up then skips verification too). A missing key on an older server
// means reset is available whenever "password" is.
// "guest_start" is whether a signed-out device may start as a guest without
// an invite (D-79: the app opens straight into a household, the account
// comes later); absent or false, the app keeps the account-first welcome.
// "spoken_invites" says an invite also answers spoken_code, a 4-character
// code for 48 hours that works wherever a code does.
// "email" is whether the server can send email at all (an email provider is
// set up): without it the app hides email notifications. A missing key on an
// older server means the app shows them as before.
// "pinwall_reminder_edit" says a note's edit takes remind_at; an older
// server refuses the field, so the app offers the change only when told.
// "member_stay" says PUT/DELETE /groups/{id}/members/{user_id}/stay exist
// (a temporary member's last day, D-62); the app offers it only when told.
// "household_seniority" says a household has no admin (D-82): the app
// offers what each member list row's can_remove and can_ask_moved_out say,
// and without it keeps the admin UI it had.
// "meal_plan_entries" says a planned meal can be leftovers or eating out; an
// older server refuses kind and note, so the app sends them only when told.
// "item_links" says a list item takes what it is for (a planned meal, a
// chore's supplies); an older server refuses the fields, so the app sends
// them only when told. "receipt_ink" and "trip_expense_lists" likewise say
// an item's tick takes ticked_by_expense_id and an expense takes
// list_item_ids (plans/072); "away_handoffs" says the chores' reads answer
// include=handoffs and include=ended.
// "expense_split_edit" says an expense's edit takes fx_rate, base_amount,
// split_mode and splits; "recipe_content_edit" says a recipe's edit takes
// ingredients and steps. An older server refuses those fields, and with them
// the whole edit, so the app offers each change only when told.
func (h *OAuthHandler) GetProviders(w http.ResponseWriter, r *http.Request) {
	body := map[string]any{
		"google":         h.googleClient.Configured(),
		"apple":          h.appleClient.Configured(),
		"password":       h.passwordAuth,
		"password_reset": h.passwordAuth && h.emailOn,
		"guest":          h.guestAuth,
		"guest_start":    h.guestStart,
		// POST /groups/{id}/members answers spoken_code (48 hours), which
		// GET /invites/{code}/preview, POST /groups/join and invite_code take.
		"spoken_invites": true,
		// POST /auth/handover answers a code that signs its person in on
		// another device; look, take and taken go with it, and
		// POST /auth/sign-out-others. A code is also {web_app_url}/join/{code}.
		"handover": true,
		"email":    h.emailOn,
		// PUT /pinwall/posts/{id} takes remind_at (set, move, clear).
		"pinwall_reminder_edit": true,
		// PUT/DELETE /groups/{id}/members/{user_id}/stay.
		"member_stay": true,
		// A household without an admin (D-82): who moved in first decides.
		// GET /groups/{id}/members sends first_joined_at, can_remove and
		// can_ask_moved_out; .../moved-out and .../restore exist; former
		// members read their own money (GET /finance/former-households).
		"household_seniority": true,
		// "That was me" (plans/071, D-83): GET /groups/{id}/claims and
		// /groups/{id}/members/{user_id}/claim (GET, POST, DELETE, /confirm).
		"member_merge": true,
		// Meal plans take kind and note (leftovers, eating out) on
		// POST/PATCH /meal-plans, and include=entries returns them on
		// GET /meal-plans, /calendar and /groups/{id}/home.
		"meal_plan_entries": true,
		// List items take for_meal_plan_id and for_chore_id (plans/072
		// threads) on POST /lists/{id}/items, .../items/add and PATCH
		// .../items/{item_id}, and send them back.
		"item_links": true,
		// PATCH /lists/{id}/items/{item_id} takes ticked_by_expense_id with a
		// tick, the expense whose receipt ticked the line, and list items
		// send it back (plans/072 thread 3, receipt ink).
		"receipt_ink": true,
		// GET /chores/current?include=handoffs sends who a turn was passed
		// on from and why, and GET /chores/away?include=ended the reader's
		// own time away that ended lately (plans/072 thread 6).
		"away_handoffs": true,
		// GET /chores/current?include=plan sends who did what lately, the
		// chores put away and one offer; POST /chores/{id}/offer answers it;
		// POST /chores/{id}/complete takes done_by, and a turn can be given to
		// someone (PATCH /chores/{id}/pending with assignee_id) and says so.
		"chore_plan": true,
		// The same read sends each chore's subtasks with who ticked what when,
		// and each done turn's id, whose it was and who said thanks; PUT and
		// DELETE /chores/{id}/turns/{turn_id}/thanks say it and take it back.
		// The subtasks are to do again with the next turn.
		"chore_note": true,
		// PUT and DELETE /cleaning-plans/{id} and its swaps, and
		// GET /chores/current?include=cleaning, which answers the chores and
		// the household's cleaning plan as one object (plans/076).
		"cleaning_plan": true,
		// POST /expenses takes list_item_ids: the shopping trip's lines the
		// expense paid for, marked as charged like "Generate expense" does
		// (plans/072 thread 2).
		"trip_expense_lists": true,
		// How many bought-together links one purchase upload may carry
		// (POST /groups/{id}/grocery/purchases). A missing key means 250.
		"purchase_peer_links": maxPurchasePeerLinks,
		// The household's sections (GET /groups/{id}/sections, plans/064).
		"sections": true,
		// PATCH /expenses/{id} takes fx_rate, base_amount, split_mode, splits.
		"expense_split_edit": true,
		// PATCH /recipes/{id} takes ingredients and steps.
		"recipe_content_edit": true,
		// POST /recurring-expenses takes anchor_day (a rule's first charge
		// on a short month's last day keeps to the 31st after it).
		"recurring_anchor_day": true,
		// Who may create a new account: "open", "invite" (bring a household
		// invite code: invite_code on register, on POST /auth/guest and on
		// the OAuth start) or "closed". A missing key means open.
		// Before the first account "invite" and "closed" say open too.
		"signup": h.signup.ModeNow(r.Context()),
		// See apiLevel. A missing key is a server from before it.
		"api_level": apiLevel,
	}
	// There only while no email can go out (the provider refuses or does not
	// answer): whatever needs an emailed code answers 503 email_unavailable,
	// so the app offers another way in.
	if h.emailDown != nil && h.emailDown() {
		body["email_down"] = true
	}
	// Where this server's web app is (FRONTEND_URL), so the links an app
	// shares (household invites) open this server and not the hosted one.
	// A missing key means the app falls back to its own idea of the address.
	if h.frontendURL != "" {
		body["web_app_url"] = h.frontendURL
	}
	// A self-host whose owner can see how the server is doing
	// (GET /server/status); absent on the hosted service.
	if h.serverStatus {
		body["server_status"] = true
	}
	api.RespondJSON(w, http.StatusOK, body)
}

// GetGoogle initiates Google OAuth by redirecting to the provider.
func (h *OAuthHandler) GetGoogle(w http.ResponseWriter, r *http.Request) {
	redirectURI := r.URL.Query().Get("redirect_uri")
	if redirectURI == "" {
		api.RespondError(w, &api.ValidationError{Field: "redirect_uri", Message: "redirect_uri is required"})
		return
	}
	if !h.googleClient.AllowRedirect(redirectURI) {
		api.RespondError(w, &api.ValidationError{Field: "redirect_uri", Message: "redirect URI not allowed"})
		return
	}

	state, err := generateState()
	if err != nil {
		api.RespondError(w, err)
		return
	}
	verifier, err := generateState()
	if err != nil {
		api.RespondError(w, err)
		return
	}
	authURL := h.googleClient.AuthURL(state, verifier)

	h.setOAuthCookie(w, oauthStateCookieName, state, 600, r)
	h.setOAuthCookie(w, oauthRedirectCookieName, base64.URLEncoding.EncodeToString([]byte(redirectURI)), 600, r)
	h.setOAuthCookie(w, oauthPKCECookieName, verifier, 600, r)
	h.stashRoundTrip(w, r)
	http.Redirect(w, r, authURL, http.StatusFound)
}

func (h *OAuthHandler) clearOAuthCookie(w http.ResponseWriter, name string, r *http.Request) {
	http.SetCookie(w, &http.Cookie{
		Name:     name,
		Value:    "",
		Path:     "/",
		HttpOnly: true,
		Secure:   h.cookieSecure(r),
		SameSite: http.SameSiteLaxMode,
		MaxAge:   -1,
	})
}

func (h *OAuthHandler) setOAuthCookie(w http.ResponseWriter, name, value string, maxAge int, r *http.Request) {
	secure := h.cookieSecure(r)
	// The Apple provider callback arrives as a cross-site POST navigation
	// (response_mode=form_post); SameSite=Lax cookies are NOT sent on cross-site
	// POSTs, so the state/redirect cookies would be missing and login would fail.
	// SameSite=None fixes that, but browsers only accept None with Secure — fall
	// back to Lax when the connection isn't secure (local http dev, where the
	// external OAuth providers aren't used anyway).
	sameSite := http.SameSiteLaxMode
	if secure {
		sameSite = http.SameSiteNoneMode
	}
	http.SetCookie(w, &http.Cookie{
		Name:     name,
		Value:    value,
		Path:     "/",
		HttpOnly: true,
		Secure:   secure,
		SameSite: sameSite,
		MaxAge:   maxAge,
	})
}

func (h *OAuthHandler) cookieSecure(r *http.Request) bool {
	if r.TLS != nil {
		return true
	}
	return strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https")
}

// isFormPost reports whether the request is a form-encoded POST, i.e. Apple's
// response_mode=form_post callback rather than a native/SPA JSON POST.
func isFormPost(r *http.Request) bool {
	if r.Method != http.MethodPost {
		return false
	}
	ct := r.Header.Get("Content-Type")
	return strings.HasPrefix(ct, "application/x-www-form-urlencoded") ||
		strings.HasPrefix(ct, "multipart/form-data")
}

// PostGoogleCallback handles the Google OAuth callback.
func (h *OAuthHandler) PostGoogleCallback(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Code        string `json:"code"`
		RedirectURI string `json:"redirect_uri"`
		State       string `json:"state"`
		RememberMe  bool   `json:"remember_me"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	cookie, err := r.Cookie(oauthStateCookieName)
	if err != nil || cookie.Value == "" || cookie.Value != req.State {
		h.clearOAuthCookie(w, oauthStateCookieName, r)
		h.clearOAuthCookie(w, oauthPKCECookieName, r)
		api.RespondError(w, &api.ValidationError{Message: "invalid oauth state"})
		return
	}
	h.clearOAuthCookie(w, oauthStateCookieName, r)
	verifier, err := h.pkceVerifier(r)
	h.clearOAuthCookie(w, oauthPKCECookieName, r)
	h.clearOAuthCookie(w, oauthInviteCookieName, r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	user, access, refresh, err := h.service.GoogleLogin(r.Context(), req.Code, req.RedirectURI, verifier)
	triedSignIn(watch.GateSignInGoogle, r, err)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	respondSession(w, r, h.sessions, http.StatusOK, user, access, refresh, req.RememberMe)
}

// stashRoundTrip keeps what the app sent with the initiation request for the
// callback: a guest's link token (`link`) and the app's own state
// (`app_state`). One absent from this start clears what a round-trip
// abandoned in this browser left, so a plain sign-in stays a sign-in.
func (h *OAuthHandler) stashRoundTrip(w http.ResponseWriter, r *http.Request) {
	for param, cookie := range map[string]string{"link": oauthLinkCookieName, "app_state": oauthAppStateCookieName, "invite_code": oauthInviteCookieName} {
		if value := r.URL.Query().Get(param); value != "" {
			h.setOAuthCookie(w, cookie, value, 600, r)
		} else {
			h.clearOAuthCookie(w, cookie, r)
		}
	}
}

// GetGoogleCallback handles a provider redirect, completes login server-side,
// and redirects back to the client callback URL with issued tokens.
func (h *OAuthHandler) GetGoogleCallback(w http.ResponseWriter, r *http.Request) {
	h.completeRedirectFlow(w, r, "google", func(linkGuestID *uuid.UUID) (*servicesOAuthResult, error) {
		verifier, verifierErr := h.pkceVerifier(r)
		if verifierErr != nil {
			return nil, verifierErr
		}
		code := r.URL.Query().Get("code")
		if linkGuestID != nil {
			handoff, err := h.service.GoogleLinkHandoff(r.Context(), *linkGuestID, code, "", verifier)
			return &servicesOAuthResult{linkHandoff: handoff}, err
		}
		user, err := h.service.GoogleIdentity(r.Context(), code, "", verifier)
		return &servicesOAuthResult{user: user}, err
	})
}

// GetApple initiates Apple OAuth by redirecting to the provider.
func (h *OAuthHandler) GetApple(w http.ResponseWriter, r *http.Request) {
	redirectURI := r.URL.Query().Get("redirect_uri")
	if redirectURI == "" {
		api.RespondError(w, &api.ValidationError{Field: "redirect_uri", Message: "redirect_uri is required"})
		return
	}
	if !h.appleClient.AllowRedirect(redirectURI) {
		api.RespondError(w, &api.ValidationError{Field: "redirect_uri", Message: "redirect URI not allowed"})
		return
	}

	state, err := generateState()
	if err != nil {
		api.RespondError(w, err)
		return
	}
	verifier, err := generateState()
	if err != nil {
		api.RespondError(w, err)
		return
	}
	authURL := h.appleClient.AuthURL(state, verifier)

	h.setOAuthCookie(w, oauthStateCookieName, state, 600, r)
	h.setOAuthCookie(w, oauthRedirectCookieName, base64.URLEncoding.EncodeToString([]byte(redirectURI)), 600, r)
	h.setOAuthCookie(w, oauthPKCECookieName, verifier, 600, r)
	h.stashRoundTrip(w, r)
	http.Redirect(w, r, authURL, http.StatusFound)
}

// PostAppleCallback handles the Apple OAuth callback.
//
// Apple's web sign-in uses response_mode=form_post (required when name/email
// scopes are requested), so it delivers the callback as a form-encoded, cross-
// site POST navigation. Those go through the server-side redirect flow, exactly
// like the GET callback. Native/SPA clients instead POST JSON and receive the
// token pair in the response body.
func (h *OAuthHandler) PostAppleCallback(w http.ResponseWriter, r *http.Request) {
	if isFormPost(r) {
		h.completeRedirectFlow(w, r, "apple", func(linkGuestID *uuid.UUID) (*servicesOAuthResult, error) {
			verifier, verifierErr := h.pkceVerifier(r)
			if verifierErr != nil {
				return nil, verifierErr
			}
			return h.appleIdentityOrLink(r, linkGuestID, r.FormValue("code"), r.FormValue("id_token"), verifier)
		})
		return
	}

	var req struct {
		Code        string `json:"code"`
		RedirectURI string `json:"redirect_uri"`
		IDToken     string `json:"id_token"`
		State       string `json:"state"`
		RememberMe  bool   `json:"remember_me"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	cookie, err := r.Cookie(oauthStateCookieName)
	if err != nil || cookie.Value == "" || cookie.Value != req.State {
		h.clearOAuthCookie(w, oauthStateCookieName, r)
		h.clearOAuthCookie(w, oauthPKCECookieName, r)
		api.RespondError(w, &api.ValidationError{Message: "invalid oauth state"})
		return
	}
	h.clearOAuthCookie(w, oauthStateCookieName, r)
	verifier, err := h.pkceVerifier(r)
	h.clearOAuthCookie(w, oauthPKCECookieName, r)
	h.clearOAuthCookie(w, oauthInviteCookieName, r)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	user, access, refresh, err := h.service.AppleLogin(r.Context(), req.Code, req.RedirectURI, req.IDToken, verifier)
	triedSignIn(watch.GateSignInApple, r, err)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	respondSession(w, r, h.sessions, http.StatusOK, user, access, refresh, req.RememberMe)
}

// GetAppleCallback handles a provider redirect, completes login server-side,
// and redirects back to the client callback URL with issued tokens.
func (h *OAuthHandler) GetAppleCallback(w http.ResponseWriter, r *http.Request) {
	h.completeRedirectFlow(w, r, "apple", func(linkGuestID *uuid.UUID) (*servicesOAuthResult, error) {
		verifier, verifierErr := h.pkceVerifier(r)
		if verifierErr != nil {
			return nil, verifierErr
		}
		return h.appleIdentityOrLink(r, linkGuestID, r.URL.Query().Get("code"), r.URL.Query().Get("id_token"), verifier)
	})
}

func (h *OAuthHandler) appleIdentityOrLink(r *http.Request, linkGuestID *uuid.UUID, code, idToken, verifier string) (*servicesOAuthResult, error) {
	if linkGuestID != nil {
		handoff, err := h.service.AppleLinkHandoff(r.Context(), *linkGuestID, code, "", idToken, verifier)
		return &servicesOAuthResult{linkHandoff: handoff}, err
	}
	user, err := h.service.AppleIdentity(r.Context(), code, "", idToken, verifier)
	return &servicesOAuthResult{user: user}, err
}

func (h *OAuthHandler) pkceVerifier(r *http.Request) (string, error) {
	cookie, err := r.Cookie(oauthPKCECookieName)
	if err != nil || cookie.Value == "" {
		return "", &api.ValidationError{Message: "missing oauth PKCE verifier"}
	}
	return cookie.Value, nil
}

// servicesOAuthResult is a finished provider round-trip: the user a sign-in
// resolved to, or for a guest link the handoff the guest's app completes it
// with.
type servicesOAuthResult struct {
	user        *models.User
	linkHandoff string
}

func (h *OAuthHandler) completeRedirectFlow(
	w http.ResponseWriter,
	r *http.Request,
	provider string,
	login func(linkGuestID *uuid.UUID) (*servicesOAuthResult, error),
) {
	// A link cookie means a guest started this round-trip from inside the
	// app. It is read before anything can fail so the app is always told it
	// was an upgrade, and so an abandoned attempt leaves no cookie behind.
	linkToken := ""
	if cookie, err := r.Cookie(oauthLinkCookieName); err == nil {
		linkToken = cookie.Value
	}
	linked := linkToken != ""
	back := callbackMarks{linked: linked}
	if cookie, err := r.Cookie(oauthAppStateCookieName); err == nil {
		back.appState = cookie.Value
	}
	clearAll := func() {
		h.clearOAuthCookie(w, oauthStateCookieName, r)
		h.clearOAuthCookie(w, oauthRedirectCookieName, r)
		h.clearOAuthCookie(w, oauthPKCECookieName, r)
		h.clearOAuthCookie(w, oauthLinkCookieName, r)
		h.clearOAuthCookie(w, oauthAppStateCookieName, r)
		h.clearOAuthCookie(w, oauthInviteCookieName, r)
	}

	finalRedirectURI, err := h.finalRedirectURI(r)
	// The start only keeps an address from the allowlist. It is checked again
	// here: whatever the browser hands back, the sign-in is never sent on to
	// an address that is not ours.
	if err == nil && !h.allowsRedirect(provider, finalRedirectURI) {
		err = &api.ValidationError{Field: "redirect_uri", Message: "redirect URI not allowed"}
	}
	if err != nil {
		clearAll()
		api.RespondError(w, err)
		return
	}

	requestState := r.FormValue("state")
	cookie, err := r.Cookie(oauthStateCookieName)
	if err != nil || cookie.Value == "" || cookie.Value != requestState {
		clearAll()
		http.Redirect(w, r, h.redirectWithError(finalRedirectURI, provider, "invalid oauth state", back), http.StatusFound)
		return
	}

	clearAll()

	if providerError := r.FormValue("error"); providerError != "" {
		// Someone changing their mind is no news; anything else is the way in
		// being set up wrongly at the provider.
		if providerError != "access_denied" && providerError != "user_cancelled_authorize" {
			watch.Tried(oauthGate(provider), middleware.LimitAddress(r), false)
			watch.Count(string(oauthGate(provider)), "failed")
			log.Warn().Str("provider", provider).Str("error", providerError).Msg("the provider refused a sign-in")
		}
		http.Redirect(w, r, h.redirectWithError(finalRedirectURI, provider, providerError, back), http.StatusFound)
		return
	}

	var linkGuestID *uuid.UUID
	if linked {
		guestID, err := h.service.ConsumeLinkToken(r.Context(), linkToken)
		if err != nil {
			http.Redirect(w, r, h.redirectWithError(finalRedirectURI, provider, oauthRefusal(r, provider, err), back), http.StatusFound)
			return
		}
		linkGuestID = &guestID
	}

	result, err := login(linkGuestID)
	triedSignIn(oauthGate(provider), r, err)
	if err != nil {
		http.Redirect(w, r, h.redirectWithError(finalRedirectURI, provider, oauthRefusal(r, provider, err), back), http.StatusFound)
		return
	}

	handoff := result.linkHandoff
	if handoff == "" {
		handoff, err = h.service.CreateHandoff(r.Context(), result.user.ID)
	}
	if err != nil {
		http.Redirect(w, r, h.redirectWithError(finalRedirectURI, provider, "oauth handoff failed", back), http.StatusFound)
		return
	}
	http.Redirect(
		w,
		r,
		h.redirectWithHandoff(finalRedirectURI, provider, handoff, back),
		http.StatusFound,
	)
}

func (h *OAuthHandler) allowsRedirect(provider, redirectURI string) bool {
	if provider == "apple" {
		return h.appleClient.AllowRedirect(redirectURI)
	}
	return h.googleClient.AllowRedirect(redirectURI)
}

func (h *OAuthHandler) finalRedirectURI(r *http.Request) (string, error) {
	cookie, err := r.Cookie(oauthRedirectCookieName)
	if err != nil || cookie.Value == "" {
		return "", &api.ValidationError{Field: "redirect_uri", Message: "missing redirect URI"}
	}

	raw, err := base64.URLEncoding.DecodeString(cookie.Value)
	if err != nil {
		return "", &api.ValidationError{Field: "redirect_uri", Message: "invalid redirect URI"}
	}
	return string(raw), nil
}

// callbackMarks is what the app gets back with the outcome of a round-trip:
// whether it was a guest upgrade rather than a sign-in, and the state the
// app sent when it started it.
type callbackMarks struct {
	linked   bool
	appState string
}

func (m callbackMarks) addTo(values url.Values) {
	if m.linked {
		values.Set("link", "1")
	}
	if m.appState != "" {
		values.Set("app_state", m.appState)
	}
}

// redirectWithHandoff sends the client its one-time handoff code, marked
// with [back].
func (h *OAuthHandler) redirectWithHandoff(finalRedirectURI, provider, handoff string, back callbackMarks) string {
	redirectURL, err := url.Parse(finalRedirectURI)
	if err != nil {
		return finalRedirectURI
	}
	tokens := url.Values{}
	tokens.Set("provider", provider)
	tokens.Set("handoff", handoff)
	back.addTo(tokens)
	redirectURL.RawQuery = ""
	redirectURL.Fragment = ""
	// Custom-scheme deep links (mitlist://) must use the query string: mobile
	// OS handlers and Flutter's router read queryParameters, not fragments.
	if redirectURL.Scheme == "mitlist" || strings.Contains(finalRedirectURI, "#") {
		redirectURL.RawQuery = tokens.Encode()
	} else {
		redirectURL.Fragment = tokens.Encode()
	}
	return redirectURL.String()
}

func (h *OAuthHandler) ExchangeHandoff(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Code       string `json:"code"`
		RememberMe bool   `json:"remember_me"`
	}
	if err := decodeJSON(r, &req); err != nil || req.Code == "" {
		api.RespondError(w, &api.ValidationError{Field: "code", Message: "handoff code is required"})
		return
	}
	user, access, refresh, err := h.service.ExchangeHandoff(r.Context(), req.Code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondSession(w, r, h.sessions, http.StatusOK, user, access, refresh, req.RememberMe)
}

func oauthGate(provider string) watch.Gate {
	if provider == "apple" {
		return watch.GateSignInApple
	}
	return watch.GateSignInGoogle
}

// oauthRefusal is what the app is told of a sign-in that failed. A refusal of
// ours says why; a failure is logged, as nobody else hears of it (the answer
// is a redirect), and its inner workings stay here.
func oauthRefusal(r *http.Request, provider string, err error) string {
	if api.HTTPStatusForError(err) < http.StatusInternalServerError {
		return err.Error()
	}
	log.Warn().Err(err).Str("provider", provider).Str("kind", string(watch.KindOf(err))).
		Str("request_id", middleware.GetRequestID(r.Context())).Msg("a sign-in failed")
	return "the sign-in could not be completed; try again"
}

func (h *OAuthHandler) redirectWithError(finalRedirectURI, provider, message string, back callbackMarks) string {
	redirectURL, err := url.Parse(finalRedirectURI)
	if err != nil {
		return finalRedirectURI
	}
	query := redirectURL.Query()
	query.Set("provider", provider)
	query.Set("error", message)
	back.addTo(query)
	redirectURL.RawQuery = query.Encode()
	redirectURL.Fragment = ""
	return redirectURL.String()
}

func generateState() (string, error) {
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		return "", fmt.Errorf("crypto RNG: %w", err)
	}
	return base64.URLEncoding.EncodeToString(b), nil
}
