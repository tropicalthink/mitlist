package handlers

import (
	"encoding/base64"
	"errors"
	"fmt"
	"net/http"
	"slices"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	appcheckservice "github.com/mitlist-app/mitlist/internal/services/appcheck"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
	turnstileservice "github.com/mitlist-app/mitlist/internal/services/turnstile"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// AuthHandler exposes authentication and user management endpoints.
type AuthHandler struct {
	cfg               *config.Config
	userService       *services.UserService
	guestService      *services.GuestService
	oauthService      *services.OAuthService
	jwtService        *jwtservice.Service
	appCheck          *appcheckservice.Verifier
	turnstile         *turnstileservice.Verifier
	credentialService *services.IntegrationCredentialService
	// signup decides whether a new guest may be made (SIGNUP_MODE); nil is
	// open.
	signup *services.SignupPolicy
	// dataExport serves GET /auth/me/export; nil leaves the route out.
	dataExport *repositories.DataExportRepository
	// handover serves POST /auth/handover; nil leaves the routes out.
	handover *services.HandoverService
}

// SetSignupPolicy sets who may create a guest account.
func (h *AuthHandler) SetSignupPolicy(p *services.SignupPolicy) { h.signup = p }

// SetDataExport enables the signed-in person's data export.
func (h *AuthHandler) SetDataExport(e *repositories.DataExportRepository) { h.dataExport = e }

// NewAuthHandler creates an AuthHandler with explicit dependencies.
func NewAuthHandler(
	cfg *config.Config,
	userService *services.UserService,
	guestService *services.GuestService,
	oauthService *services.OAuthService,
	jwtService *jwtservice.Service,
	appCheck ...*appcheckservice.Verifier,
) *AuthHandler {
	var verifier *appcheckservice.Verifier
	if len(appCheck) > 0 {
		verifier = appCheck[0]
	}
	return &AuthHandler{
		cfg:          cfg,
		userService:  userService,
		guestService: guestService,
		oauthService: oauthService,
		jwtService:   jwtService,
		appCheck:     verifier,
	}
}

// SetIntegrationCredentialService enables management of non-interactive,
// scoped credentials without weakening the type-safe constructor used by
// tests and embedded servers.
func (h *AuthHandler) SetIntegrationCredentialService(service *services.IntegrationCredentialService) {
	h.credentialService = service
}

// SetTurnstileVerifier wires web attestation for guest creation. It is a
// setter rather than a constructor argument for the same reason as the
// credential service: the constructor is used by tests and embedded servers
// that have no business knowing about Cloudflare.
func (h *AuthHandler) SetTurnstileVerifier(verifier *turnstileservice.Verifier) {
	h.turnstile = verifier
}

// errPasswordAuthDisabled is the answer for every password route on a server
// that runs without PASSWORD_AUTH_ENABLED. A 403 with a stable message, not a
// 404: the route exists, this deployment has chosen not to offer it, and a
// client that skipped /oauth/providers should learn why rather than retry.
var errPasswordAuthDisabled = &api.PermissionDeniedError{
	Message: "email and password sign-in is disabled on this server",
}

// errGuestAuthDisabled is the answer for guest creation on a server that runs
// without GUEST_AUTH_ENABLED. Same shape as errPasswordAuthDisabled: a 403
// with a stable message, so a client that skipped /oauth/providers learns
// the door is closed rather than retrying.
var errGuestAuthDisabled = &api.PermissionDeniedError{
	Message: "guest accounts are disabled on this server",
}

// requireGuestAuth guards the creation of new guest accounts. Only creation:
// a guest who already exists must still be able to refresh, convert and
// link a provider, or turning the flag off would strand them.
func (h *AuthHandler) requireGuestAuth(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if h.cfg == nil || !h.cfg.GuestAuthEnabled {
			api.RespondError(w, errGuestAuthDisabled)
			return
		}
		next.ServeHTTP(w, r)
	})
}

// requirePasswordAuth guards every route that creates, checks or changes a
// password. Registration is included: an account registered here can only
// ever sign in with a password, so it is pointless where passwords are off.
func (h *AuthHandler) requirePasswordAuth(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if h.cfg == nil || !h.cfg.PasswordAuthEnabled {
			api.RespondError(w, errPasswordAuthDisabled)
			return
		}
		next.ServeHTTP(w, r)
	})
}

// RegisterRoutes mounts all auth routes under the provided router.
func (h *AuthHandler) RegisterRoutes(r chi.Router) {
	r.Route("/auth", func(r chi.Router) {
		r.Post("/token/refresh", h.Refresh)
		r.Post("/logout", h.Logout)
		r.With(h.requireGuestAuth).Post("/guest", h.CreateGuest)
		h.registerHandover(r)

		// Email + password (public), only where the operator turned it on.
		r.Group(func(r chi.Router) {
			r.Use(h.requirePasswordAuth)
			r.Post("/register", h.Register)
			r.Post("/verify-email", h.VerifyEmail)
			r.Post("/verify-email/resend", h.ResendEmailVerification)
			r.Post("/login", h.Login)
			r.Post("/password-reset", h.PasswordReset)
			r.Post("/password-reset/confirm", h.PasswordResetConfirm)
		})

		// Protected routes
		r.Group(func(r chi.Router) {
			r.Use(middleware.Auth(h.jwtService, h.userService))
			r.Get("/me", h.GetMe)
			r.Patch("/me", h.UpdateMe)
			r.Delete("/me", h.DeleteMe)
			if h.dataExport != nil {
				r.Get("/me/export", h.ExportMe)
			}
			r.With(h.requirePasswordAuth).Post("/change-password", h.ChangePassword)
			r.With(h.requirePasswordAuth).Post("/guest/convert", h.ConvertGuest)
			r.With(h.requirePasswordAuth).Post("/claim-account", h.ClaimAccount)
			r.Post("/oauth-link", h.CreateOAuthLink)
			r.Post("/oauth-link/complete", h.CompleteOAuthLink)
			h.registerOwnHandover(r)

			// Push subscriptions (web push)
			r.Post("/push-subscriptions", h.CreatePushSubscription)
			r.Get("/push-subscriptions", h.ListPushSubscriptions)
			r.Delete("/push-subscriptions/{id}", h.DeletePushSubscription)

			// Device tokens (FCM — mobile push)
			r.Post("/device-tokens", h.CreateDeviceToken)
			r.Delete("/device-tokens/{id}", h.DeleteDeviceToken)

			if h.credentialService != nil {
				credentialHandler := NewIntegrationCredentialHandler(h.credentialService)
				credentialHandler.RegisterRoutes(r)
			}
		})
	})
}

// ---------------------------------------------------------------------------
// Request / Response shapes
// ---------------------------------------------------------------------------

type registerReq struct {
	Email     string `json:"email"`
	Password  string `json:"password"`
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
	// RememberMe: see loginReq. Used when the server signs the account in at
	// once (no email provider).
	RememberMe bool `json:"remember_me"`
	// InviteCode is the household invite the person came with; an
	// invite-only server (SIGNUP_MODE=invite) needs one that still works.
	InviteCode string `json:"invite_code"`
}

type loginReq struct {
	Email    string `json:"email"`
	Password string `json:"password"`
	// RememberMe keeps a web session's refresh cookie across browser
	// restarts. Apps that do not send it get a cookie that ends with the
	// browser, as before.
	RememberMe bool `json:"remember_me"`
}

type refreshReq struct {
	RefreshToken string `json:"refresh_token"`
}

type passwordResetReq struct {
	Email string `json:"email"`
}

// Claim, on verify and resend, is the reference the sign-up or the sign-in to
// a pending sign-up answered with. An app sends it so
// its resend and its code apply to that claim alone; a code from an email
// link comes without one.
type verifyEmailReq struct {
	Token string `json:"token"`
	Claim string `json:"claim"`
	// RememberMe: see loginReq.
	RememberMe bool `json:"remember_me"`
}

type resendVerificationReq struct {
	Email string `json:"email"`
	Claim string `json:"claim"`
}

type passwordResetConfirmReq struct {
	Token       string `json:"token"`
	NewPassword string `json:"new_password"`
	RememberMe  bool   `json:"remember_me"`
}

type updateMeReq struct {
	FirstName         *string `json:"first_name,omitempty"`
	LastName          *string `json:"last_name,omitempty"`
	AvatarURL         *string `json:"avatar_url,omitempty"`
	TipsEmailsEnabled *bool   `json:"tips_emails_enabled,omitempty"`
	// Language is the app's UI language ("" clears it); see
	// validation.SupportedLanguages.
	Language *string `json:"language,omitempty"`
	// TimeZone is the device's IANA zone; a household nobody gave a zone
	// takes the one most of its members report.
	TimeZone *string `json:"time_zone,omitempty"`
}

type changePasswordReq struct {
	OldPassword string `json:"old_password"`
	NewPassword string `json:"new_password"`
}

// createGuestReq is POST /auth/guest's optional body (D-79).
type createGuestReq struct {
	FirstName string `json:"first_name"`
	Language  string `json:"language"`
	TimeZone  string `json:"time_zone"`
}

type convertGuestReq struct {
	Email     string `json:"email"`
	Password  string `json:"password"`
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
}

type claimAccountReq struct {
	Password  string `json:"password"`
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
}

type tokenPairResp struct {
	User         *models.User `json:"user,omitempty"`
	AccessToken  string       `json:"access_token"`
	RefreshToken string       `json:"refresh_token,omitempty"`
}

const refreshCookieName = "mitlist_refresh"

// unrememberedIdle is how long a browser session without "Remember me" may go
// unused.
const unrememberedIdle = 7 * 24 * time.Hour

func isWebClient(r *http.Request) bool { return r.Header.Get("X-Mitlist-Client") == "web" }

// setBrowserRefreshCookie sets the web refresh cookie. A zero until makes it
// a session cookie that ends with the browser; otherwise it lasts until then.
func setBrowserRefreshCookie(w http.ResponseWriter, r *http.Request, refresh string, until time.Time) {
	if !isWebClient(r) {
		return
	}
	secure := r.TLS != nil || r.Header.Get("X-Forwarded-Proto") == "https"
	sameSite := http.SameSiteLaxMode
	if secure {
		sameSite = http.SameSiteNoneMode
	}
	cookie := &http.Cookie{
		Name: refreshCookieName, Value: refresh, Path: "/", HttpOnly: true,
		Secure: secure, SameSite: sameSite,
	}
	if !until.IsZero() {
		cookie.Expires = until
		cookie.MaxAge = int(time.Until(until).Seconds())
	}
	http.SetCookie(w, cookie)
}

// outlivesBrowser reports whether a session's web cookie stays when the browser
// closes: Remember me was ticked, or it is a guest's. A guest has no email or
// password to come back with, so a cookie that ends with the browser would end
// the account and its household with it.
func outlivesBrowser(claims *jwtservice.Claims) bool {
	return claims.Remember || slices.Contains(claims.Roles, "guest")
}

// lapsed reports whether a browser session that was not asked to stay has gone
// unused for a week: its cookie goes with the browser, but some browsers bring
// their cookies back.
func lapsed(claims *jwtservice.Claims, now time.Time) bool {
	return !outlivesBrowser(claims) && claims.IssuedAt != nil && now.Sub(claims.IssuedAt.Time) > unrememberedIdle
}

// rememberedUntil is when the web cookie for a refresh token expires: the
// token's own expiry if the session outlives the browser, else zero (a session
// cookie).
func (h *AuthHandler) rememberedUntil(refresh string) time.Time {
	claims, err := h.jwtService.ParseRefreshToken(refresh)
	if err != nil || !outlivesBrowser(claims) || claims.ExpiresAt == nil {
		return time.Time{}
	}
	return claims.ExpiresAt.Time
}

func clearBrowserRefreshCookie(w http.ResponseWriter, r *http.Request) {
	if !isWebClient(r) {
		return
	}
	secure := r.TLS != nil || r.Header.Get("X-Forwarded-Proto") == "https"
	sameSite := http.SameSiteLaxMode
	if secure {
		sameSite = http.SameSiteNoneMode
	}
	http.SetCookie(w, &http.Cookie{
		Name: refreshCookieName, Value: "", Path: "/", HttpOnly: true,
		Secure: secure, SameSite: sameSite, MaxAge: -1,
	})
}

func refreshCredential(r *http.Request, bodyToken string) string {
	if bodyToken != "" {
		return bodyToken
	}
	if isWebClient(r) {
		cookie, err := r.Cookie(refreshCookieName)
		if err != nil {
			return ""
		}
		return cookie.Value
	}
	return ""
}

// respondSession answers with a new session; when the
// web client asked to be remembered, its refresh cookie outlives the browser
// as a remembered login's does. Every way of signing in honours the choice,
// not only the password form.
func respondSession(w http.ResponseWriter, r *http.Request, sessions *jwtservice.Service, status int, user *models.User, access, refresh string, remember bool) {
	var until time.Time
	if remember && sessions != nil {
		kept, err := sessions.RememberRefreshToken(refresh)
		if err != nil {
			api.RespondError(w, err)
			return
		}
		refresh = kept
		if claims, err := sessions.ParseRefreshToken(kept); err == nil && claims.ExpiresAt != nil {
			until = claims.ExpiresAt.Time
		}
	}
	tokenResponseUntil(w, r, status, user, access, refresh, until)
}

// tokenResponseUntil answers with a new session and a web refresh cookie that lasts
// until the given time (see setBrowserRefreshCookie).
func tokenResponseUntil(w http.ResponseWriter, r *http.Request, status int, user *models.User, access, refresh string, until time.Time) {
	setBrowserRefreshCookie(w, r, refresh, until)
	if isWebClient(r) {
		refresh = ""
	}
	api.RespondJSON(w, status, tokenPairResp{User: user, AccessToken: access, RefreshToken: refresh})
}

type pushSubscriptionReq struct {
	Endpoint string `json:"endpoint"`
	P256dh   string `json:"p256dh"`
	Auth     string `json:"auth"`
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

func currentUserID(r *http.Request) (uuid.UUID, error) {
	idStr := middleware.UserIDFromContext(r.Context())
	if idStr == "" {
		return uuid.Nil, api.ErrUnauthorized
	}
	return uuid.Parse(idStr)
}

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------

func (h *AuthHandler) Register(w http.ResponseWriter, r *http.Request) {
	var req registerReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	// A spoken invite code is budgeted by the sender's address.
	ctx := services.WithClientIP(r.Context(), middleware.LimitAddress(r))
	user, claim, err := h.userService.Register(ctx, services.RegisterInput{
		Email:      req.Email,
		Password:   req.Password,
		FirstName:  req.FirstName,
		LastName:   req.LastName,
		ClientIP:   middleware.LimitAddress(r),
		InviteCode: req.InviteCode,
		Language:   requestLanguage(r),
	})
	if err != nil {
		// With no email provider a taken address is a 409, so the person can
		// sign in instead of waiting on a code that never arrives. Such a
		// server already lets anyone create an account for any address, so
		// the existence signal adds little.
		api.RespondError(w, err)
		return
	}
	if user != nil {
		// No email provider: the account was created verified, so sign it in
		// exactly as Login would (201, same body, same web refresh cookie).
		access, refresh, err := h.jwtService.GenerateTokenPair(user.ID.String(), nil)
		if err != nil {
			api.RespondError(w, err)
			return
		}
		respondSession(w, r, h.jwtService, http.StatusCreated, user, access, refresh, req.RememberMe)
		return
	}
	api.RespondJSON(w, http.StatusAccepted, map[string]any{
		"verification_required": true,
		"message":               "if the address can be registered, a verification code has been sent",
		"claim":                 claim,
	})
}

func (h *AuthHandler) VerifyEmail(w http.ResponseWriter, r *http.Request) {
	var req verifyEmailReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	user, err := h.userService.VerifyEmail(r.Context(), req.Token, req.Claim)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	access, refresh, err := h.jwtService.GenerateTokenPair(user.ID.String(), nil)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondSession(w, r, h.jwtService, http.StatusOK, user, access, refresh, req.RememberMe)
}

func (h *AuthHandler) ResendEmailVerification(w http.ResponseWriter, r *http.Request) {
	var req resendVerificationReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	// Deliberately return the same response for every address: whatever fails
	// does so before anyone looks whose it is.
	if err := h.userService.ResendEmailVerification(r.Context(), req.Email, req.Claim, middleware.LimitAddress(r), requestLanguage(r)); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, map[string]string{"message": "if the account is pending verification, a new code has been sent"})
}

func (h *AuthHandler) Login(w http.ResponseWriter, r *http.Request) {
	var req loginReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	user, access, refresh, err := h.userService.Login(r.Context(), req.Email, req.Password, middleware.LimitAddress(r))
	triedSignIn(watch.GateSignInPass, r, err)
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

func (h *AuthHandler) Refresh(w http.ResponseWriter, r *http.Request) {
	var req refreshReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	// The rotation alone decides whether the token refreshes: under the
	// session's row lock it tells a retry from a replay and revokes the family
	// on a replay, which a check in front of it would answer 401 first.
	credential := refreshCredential(r, req.RefreshToken)
	tried := func(err error) {
		if credential != "" { // a browser nobody is signed in on asks too
			watch.Tried(watch.GateRefresh, middleware.LimitAddress(r), err == nil)
		}
	}
	claims, err := h.jwtService.ParseRefreshToken(credential)
	if err != nil {
		tried(err)
		respondRefreshError(w, jwtservice.ErrInvalidToken)
		return
	}
	if isWebClient(r) && lapsed(claims, time.Now()) {
		respondRefreshError(w, jwtservice.ErrInvalidToken)
		return
	}
	userID, err := uuid.Parse(claims.Subject)
	if err != nil {
		respondRefreshError(w, jwtservice.ErrInvalidToken)
		return
	}
	// A locked guest may return only by presenting a still-valid refresh
	// session, which the rotation proves. Normal inactive accounts are not
	// reactivated here.
	var access, refresh string
	if err := h.userService.RefreshFor(r.Context(), userID, func() (err error) {
		access, refresh, err = h.jwtService.RotateRefreshToken(credential)
		tried(err)
		return err
	}); err != nil {
		respondRefreshError(w, err)
		return
	}
	tokenResponseUntil(w, r, http.StatusOK, nil, access, refresh, h.rememberedUntil(refresh))
}

// respondRefreshError answers 401 only when the session itself is over: the
// token is invalid or revoked, or the account is gone or inactive. Apps sign
// the person out on that 401, so a database hiccup must not look like one;
// it gets a 5xx and the app keeps its session and retries later.
//
// A guest switched off by hand (internal/people) must be able to come back
// when switched on, and their session is all they have: 423, which apps
// treat like a server that is busy, not the 401 that would lose it.
func respondRefreshError(w http.ResponseWriter, err error) {
	if errors.Is(err, repositories.ErrGuestStaysOff) {
		api.RespondJSON(w, http.StatusLocked, map[string]string{"error": "account_off", "message": "account is inactive"})
		return
	}
	var validationErr *api.ValidationError
	if errors.Is(err, jwtservice.ErrInvalidToken) ||
		errors.Is(err, jwtservice.ErrRevokedToken) ||
		errors.Is(err, api.ErrUnauthorized) ||
		errors.As(err, &validationErr) {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	api.RespondError(w, fmt.Errorf("token refresh: %w", err))
}

func (h *AuthHandler) Logout(w http.ResponseWriter, r *http.Request) {
	var req refreshReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if err := h.jwtService.EndSession(refreshCredential(r, req.RefreshToken), middleware.ExtractToken(r)); err != nil {
		log.Error().Err(err).Msg("sign-out was not saved")
	}

	clearBrowserRefreshCookie(w, r)
	w.WriteHeader(http.StatusNoContent)
}

func (h *AuthHandler) PasswordReset(w http.ResponseWriter, r *http.Request) {
	var req passwordResetReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	if err := h.userService.RequestPasswordReset(r.Context(), req.Email, middleware.LimitAddress(r), requestLanguage(r)); err != nil {
		// Whatever failed did so before anyone looked whose address it is, so
		// the answer reveals nothing; it beats claiming a code was sent.
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusAccepted, map[string]string{"message": "if the email exists, a reset link has been sent"})
}

func (h *AuthHandler) PasswordResetConfirm(w http.ResponseWriter, r *http.Request) {
	var req passwordResetConfirmReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	user, err := h.userService.ConfirmPasswordReset(r.Context(), req.Token, req.NewPassword)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// The emailed code proved the address; sign the person in rather than
	// sending them to type the password they just chose. The consume revoked
	// every older session, so this is the account's only live one.
	access, refresh, err := h.jwtService.GenerateTokenPair(user.ID.String(), nil)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondSession(w, r, h.jwtService, http.StatusOK, user, access, refresh, req.RememberMe)
}

func (h *AuthHandler) GetMe(w http.ResponseWriter, r *http.Request) {
	user, ok := userFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	api.RespondJSON(w, http.StatusOK, user)
}

func (h *AuthHandler) UpdateMe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req updateMeReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	user, err := h.userService.UpdateMe(r.Context(), userID, services.UpdateMeInput{
		FirstName:         req.FirstName,
		LastName:          req.LastName,
		AvatarURL:         req.AvatarURL,
		TipsEmailsEnabled: req.TipsEmailsEnabled,
		Language:          req.Language,
		TimeZone:          req.TimeZone,
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, user)
}

func (h *AuthHandler) DeleteMe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.userService.DeleteMe(r.Context(), userID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// A person may export three times at once and once an hour after that.
const (
	exportBurst  = 3
	exportRefill = 1.0 / 3600 // per second
)

// ExportMe answers with everything the person may take with them, as one
// JSON file (see repositories.DataExportRepository). Session only: the
// route sits behind the session middleware, never a widget or integration
// credential.
func (h *AuthHandler) ExportMe(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if !middleware.CheckLimit("ratelimit:export:"+userID.String(), exportBurst, exportRefill) {
		w.Header().Set("Retry-After", strconv.Itoa(int(1/exportRefill)))
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{"error": "rate limit exceeded"})
		return
	}
	data, err := h.dataExport.Export(r.Context(), userID, time.Now())
	if err != nil {
		api.RespondError(w, err)
		return
	}
	w.Header().Set("Content-Disposition", `attachment; filename="mitlist-export.json"`)
	w.Header().Set("Cache-Control", "no-store")
	api.RespondJSON(w, http.StatusOK, data)
}

func (h *AuthHandler) ChangePassword(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req changePasswordReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	if err := h.userService.ChangePassword(r.Context(), userID, req.OldPassword, req.NewPassword); err != nil {
		api.RespondError(w, err)
		return
	}
	access, refresh, err := h.jwtService.GenerateTokenPair(userID.String(), nil)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondSession(w, r, h.jwtService, http.StatusOK, nil, access, refresh, h.sessionRemembered(r, userID))
}

// sessionRemembered reports whether the web session making this request was
// signed in with Remember me, which its refresh cookie carries. A session
// that replaces it keeps the choice.
func (h *AuthHandler) sessionRemembered(r *http.Request, userID uuid.UUID) bool {
	claims, err := h.jwtService.ParseRefreshToken(refreshCredential(r, ""))
	return err == nil && outlivesBrowser(claims) && claims.Subject == userID.String()
}

// guestGate is the way a new guest came: a browser names the page's origin,
// the app in a phone has none.
func guestGate(r *http.Request) watch.Gate {
	if r.Header.Get("Origin") != "" {
		return watch.GateGuestWeb
	}
	return watch.GateGuestPhone
}

func guestWho(r *http.Request) string {
	if id := r.Header.Get("X-Mitlist-Install-ID"); id != "" {
		return id
	}
	return middleware.LimitAddress(r)
}

// triedSignIn counts a sign-in for the watch: through, turned away, or
// nothing to do with whether this way in works (a limit, a policy).
func triedSignIn(gate watch.Gate, r *http.Request, err error) {
	switch status := api.HTTPStatusForError(err); {
	case err == nil:
		watch.Tried(gate, middleware.LimitAddress(r), true)
		watch.Count(string(gate), "ok")
	// 400 is what a wrong password answers, and what everyone would get if
	// passwords could no longer be checked.
	case status == http.StatusBadRequest, status == http.StatusUnauthorized, status >= http.StatusInternalServerError:
		watch.Tried(gate, middleware.LimitAddress(r), false)
		watch.Count(string(gate), "failed")
	}
}

// refusedGuest counts a guest turned away, and why.
func refusedGuest(r *http.Request, reason string) {
	watch.Count(string(guestGate(r)), "refused_"+reason)
}

// refuseGuest answers a guest whose proof did not hold, and logs which check
// it was and what the request brought: for four months production turned every
// phone away here, because App Check was off, and the log said only 401. A
// check that could not be asked is no verdict: that is a 503, tried again.
func refuseGuest(w http.ResponseWriter, r *http.Request, check string, err error) {
	watch.Tried(guestGate(r), guestWho(r), false)
	unavailable := errors.Is(err, appcheckservice.ErrUnavailable) || errors.Is(err, turnstileservice.ErrUnavailable)
	switch {
	case unavailable:
		refusedGuest(r, check+"_unavailable")
	case errors.Is(err, appcheckservice.ErrMissing), errors.Is(err, turnstileservice.ErrMissing):
		refusedGuest(r, check+"_missing")
	default:
		refusedGuest(r, check+"_invalid")
	}
	log.Warn().
		Str("check", check).
		Str("reason", err.Error()).
		Bool("sent_app_check", r.Header.Get("X-Firebase-AppCheck") != "").
		Bool("sent_turnstile", r.Header.Get("X-Mitlist-Turnstile") != "").
		Bool("unavailable", unavailable).
		Msg("guest refused")
	if unavailable {
		w.Header().Set("Retry-After", "5")
		api.RespondJSON(w, http.StatusServiceUnavailable, map[string]string{
			"error": "the guest check is not answering; try again in a moment",
			"code":  "unavailable",
		})
		return
	}
	api.RespondError(w, api.ErrUnauthorized)
}

func (h *AuthHandler) CreateGuest(w http.ResponseWriter, r *http.Request) {
	// Attestation is deliberately enforced at the guest boundary only, and the
	// proof depends on where the caller runs: mobile presents an App Check
	// token (Play Integrity / App Attest), web presents a Turnstile token,
	// because App Check's only web provider is reCAPTCHA Enterprise.
	//
	// Whichever proof is presented must verify. The last branch is the one
	// that matters: if App Check is enforced and the caller sends no proof at
	// all, that is a rejection, not an unattested guest — otherwise omitting a
	// header would be a bypass.
	// A guest is a new account too: an invite-only server lets one in with
	// a working household invite (?invite_code=), a closed one does not.
	// Without an invite a guest starts only where guest start is on (D-79);
	// elsewhere it needs a working invite whatever the mode.
	ctx := services.WithClientIP(r.Context(), middleware.LimitAddress(r))
	r = r.WithContext(ctx)
	inviteCode := r.URL.Query().Get("invite_code")
	allow := h.signup.Allow
	if !h.cfg.GuestStartOn() {
		allow = h.signup.AllowInvited
	}
	if err := allow(ctx, inviteCode); err != nil {
		refusedGuest(r, "no_invite")
		api.RespondError(w, err)
		return
	}
	// The body is optional (older apps send none): the name the person
	// typed, the app's language and the device's zone.
	var req createGuestReq
	if err := decodeOptionalJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	language := req.Language
	if language == "" {
		language = requestLanguage(r)
	}
	installIdentity := ""
	appCheckToken := r.Header.Get("X-Firebase-AppCheck")
	appCheckOn := h.appCheck != nil && h.appCheck.Enabled()
	turnstileOn := h.turnstile != nil && h.turnstile.Enabled()

	switch {
	case appCheckOn && appCheckToken != "":
		claims, err := h.appCheck.Verify(r.Context(), appCheckToken)
		if err != nil {
			refuseGuest(w, r, "app_check", err)
			return
		}
		installIdentity = claims.QuotaIdentity(r.Header.Get("X-Mitlist-Install-ID"))
	case turnstileOn:
		result, err := h.turnstile.Verify(
			r.Context(), r.Header.Get("X-Mitlist-Turnstile"), middleware.ExtractIP(r),
		)
		if err != nil {
			refuseGuest(w, r, "turnstile", err)
			return
		}
		installIdentity = result.QuotaIdentity(r.Header.Get("X-Mitlist-Install-ID"))
	case appCheckOn:
		refuseGuest(w, r, "app_check", appcheckservice.ErrMissing)
		return
	}
	user, access, refresh, err := h.guestService.CreateGuestForIdentity(
		ctx, middleware.LimitAddress(r), installIdentity, r.Header.Get("X-Mitlist-Install-ID"),
		services.GuestProfile{FirstName: req.FirstName, Language: language, TimeZone: req.TimeZone},
	)
	if err != nil {
		if errors.Is(err, services.ErrGuestCreationLimit) {
			refusedGuest(r, "too_many")
			w.Header().Set("Retry-After", "3600")
			api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{
				"error": "guest creation limit reached; sign in or try again later",
			})
			return
		}
		watch.Tried(guestGate(r), guestWho(r), false)
		refusedGuest(r, "error")
		api.RespondError(w, err)
		return
	}
	watch.Tried(guestGate(r), guestWho(r), true)
	watch.Count(string(guestGate(r)), "let_in")
	tokenResponseUntil(w, r, http.StatusCreated, user, access, refresh, h.rememberedUntil(refresh))
}

func (h *AuthHandler) ConvertGuest(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req convertGuestReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	conv, err := h.guestService.ConvertGuest(r.Context(), userID, req.Email, req.Password, req.FirstName, req.LastName, requestLanguage(r))
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// The claim goes back with the code, so the guest's verify step proves
	// this conversion and no other sign-up on the address.
	refresh := conv.RefreshToken
	if h.sessionRemembered(r, userID) {
		if refresh, err = h.jwtService.RememberRefreshToken(refresh); err != nil {
			api.RespondError(w, err)
			return
		}
	}
	setBrowserRefreshCookie(w, r, refresh, h.rememberedUntil(refresh))
	if isWebClient(r) {
		refresh = ""
	}
	// A server with no email provider upgrades the guest at once and
	// answers without a claim: there is no code to prove.
	claim := ""
	if conv.Claim != uuid.Nil {
		claim = conv.Claim.String()
	}
	api.RespondJSON(w, http.StatusOK, struct {
		tokenPairResp
		Claim string `json:"claim,omitempty"`
	}{tokenPairResp{User: conv.User, AccessToken: conv.AccessToken, RefreshToken: refresh}, claim})
}

// CreateOAuthLink mints the one-time token a guest hands to GET /oauth/{provider}
// (as `link`) so that finishing the provider round-trip upgrades this guest
// rather than signing in someone new.
func (h *AuthHandler) CreateOAuthLink(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	user, err := h.userService.GetMe(r.Context(), userID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if !user.IsGuest {
		api.RespondError(w, &api.ValidationError{Field: "user", Message: "only a guest account can be linked to a provider"})
		return
	}
	token, err := h.oauthService.CreateLinkToken(r.Context(), userID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, map[string]any{"link_token": token, "expires_in": 600})
}

// CompleteOAuthLink upgrades the signed-in guest with the provider account
// the link's round-trip verified. Only the guest the link was minted for can
// complete it, so a link URL opened in someone else's browser attaches
// nothing.
func (h *AuthHandler) CompleteOAuthLink(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req struct {
		Code string `json:"code"`
	}
	if err := decodeJSON(r, &req); err != nil || req.Code == "" {
		api.RespondError(w, &api.ValidationError{Field: "code", Message: "link handoff code is required"})
		return
	}
	user, access, refresh, err := h.oauthService.CompleteGuestLink(r.Context(), userID, req.Code)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondSession(w, r, h.jwtService, http.StatusOK, user, access, refresh, h.sessionRemembered(r, userID))
}

func (h *AuthHandler) ClaimAccount(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req claimAccountReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	user, err := h.userService.ClaimAccount(r.Context(), userID, services.ClaimAccountInput{
		Password:  req.Password,
		FirstName: req.FirstName,
		LastName:  req.LastName,
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}
	access, refresh, err := h.jwtService.GenerateTokenPair(user.ID.String(), nil)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondSession(w, r, h.jwtService, http.StatusOK, user, access, refresh, h.sessionRemembered(r, userID))
}

// ---------------------------------------------------------------------------
// Push subscriptions (web push)
// ---------------------------------------------------------------------------

func (h *AuthHandler) CreatePushSubscription(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req pushSubscriptionReq
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	sub := &models.PushSubscription{
		UserID:   userID,
		Endpoint: req.Endpoint,
		P256dh:   req.P256dh,
		Auth:     req.Auth,
	}
	if err := h.userService.CreatePushSubscription(r.Context(), sub); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, sub)
}

func (h *AuthHandler) ListPushSubscriptions(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	subs, err := h.userService.ListPushSubscriptions(r.Context(), userID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, subs)
}

func (h *AuthHandler) DeletePushSubscription(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.userService.DeletePushSubscription(r.Context(), userID, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ---------------------------------------------------------------------------
// Device tokens (FCM — mobile push)
// ---------------------------------------------------------------------------

func (h *AuthHandler) CreateDeviceToken(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req struct {
		Platform string `json:"platform"`
		Token    string `json:"token"`
		// RelayKey is the install's push relay key, base64 (plans/056 2c).
		RelayKey *string `json:"relay_key"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	var relayKey []byte
	if req.RelayKey != nil {
		relayKey, err = base64.StdEncoding.DecodeString(*req.RelayKey)
		if err != nil {
			api.RespondError(w, &api.ValidationError{Field: "relay_key", Message: "relay_key must be base64"})
			return
		}
	}
	dt, err := h.userService.SaveDeviceToken(r.Context(), userID, req.Platform, req.Token, relayKey)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, dt)
}

func (h *AuthHandler) DeleteDeviceToken(w http.ResponseWriter, r *http.Request) {
	userID, err := currentUserID(r)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	id, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if err := h.userService.DeleteDeviceToken(r.Context(), userID, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
