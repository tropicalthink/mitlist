package handlers

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services"
	oauthclient "github.com/mitlist-app/mitlist/internal/services/oauth"
)

// fakeGoogle answers Google's token and userinfo endpoints in place of the
// real provider. Each authorization code stands for one Google account.
type fakeGoogle struct {
	accounts map[string]oauthclient.GoogleUser // by authorization code
}

func (f *fakeGoogle) RoundTrip(r *http.Request) (*http.Response, error) {
	respond := func(status int, body any) (*http.Response, error) {
		b, _ := json.Marshal(body)
		return &http.Response{
			StatusCode: status,
			Header:     http.Header{"Content-Type": []string{"application/json"}},
			Body:       io.NopCloser(strings.NewReader(string(b))),
			Request:    r,
		}, nil
	}
	switch {
	case r.URL.Host == "oauth2.googleapis.com" && r.URL.Path == "/token":
		_ = r.ParseForm()
		code := r.PostForm.Get("code")
		if _, ok := f.accounts[code]; !ok {
			return respond(http.StatusBadRequest, map[string]string{"error": "invalid_grant"})
		}
		return respond(http.StatusOK, map[string]any{"access_token": "at-" + code, "token_type": "Bearer", "expires_in": 3600})
	case r.URL.Host == "www.googleapis.com" && r.URL.Path == "/oauth2/v2/userinfo":
		code := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer at-")
		account, ok := f.accounts[code]
		if !ok {
			return respond(http.StatusUnauthorized, map[string]string{"error": "invalid_token"})
		}
		return respond(http.StatusOK, account)
	}
	return respond(http.StatusNotFound, map[string]string{"error": "unexpected request to " + r.URL.String()})
}

// newOAuthFlowRouter mounts the auth routes and the public OAuth routes as
// the server does, against a Google that answers from [accounts].
func newOAuthFlowRouter(t *testing.T, accounts map[string]oauthclient.GoogleUser) chi.Router {
	t.Helper()
	previous := http.DefaultTransport
	http.DefaultTransport = &fakeGoogle{accounts: accounts}
	t.Cleanup(func() { http.DefaultTransport = previous })

	cfg := *testCfg
	cfg.GoogleClientID = "client-id"
	cfg.GoogleClientSecret = "client-secret"
	cfg.GoogleRedirectURI = "http://localhost:8080/api/v1/oauth/google/callback"

	userRepo := newTestUserRepo()
	authRepo := newTestAuthRepo()
	ps := newTestPasswordService()
	ms := &captureMailService{}
	userSvc := services.NewUserService(userRepo, authRepo, testJWT, ps, ms)
	guestSvc := services.NewGuestServiceWithAuth(userRepo, testJWT, ps, authRepo, ms)
	oauthSvc := services.NewOAuthService(userRepo, authRepo, testJWT, oauthclient.NewGoogleClient(&cfg), oauthclient.NewAppleClient(&cfg))

	authHandler := NewAuthHandler(&cfg, userSvc, guestSvc, oauthSvc, testJWT)
	oauthHandler := NewOAuthHandler(&cfg, oauthSvc)
	r := chi.NewRouter()
	r.Route("/api/v1", func(r chi.Router) {
		authHandler.RegisterRoutes(r)
		r.Get("/oauth/google", oauthHandler.GetGoogle)
		r.Get("/oauth/google/callback", oauthHandler.GetGoogleCallback)
		r.Post("/oauth/handoff/exchange", oauthHandler.ExchangeHandoff)
	})
	return r
}

// browser is one person's web browser: it keeps the cookies the server sets.
type browser struct {
	cookies map[string]string
}

func newBrowser() *browser { return &browser{cookies: map[string]string{}} }

func (b *browser) get(t *testing.T, h http.Handler, target string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, target, nil)
	for name, value := range b.cookies {
		req.AddCookie(&http.Cookie{Name: name, Value: value})
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	for _, c := range rec.Result().Cookies() {
		if c.MaxAge < 0 || c.Value == "" {
			delete(b.cookies, c.Name)
		} else {
			b.cookies[c.Name] = c.Value
		}
	}
	return rec
}

// googleRoundTrip runs one provider round-trip in [b]: it opens [start] (a
// GET /oauth/google URL), signs in at Google as the account behind [code],
// and returns the parameters the server hands back to the app.
func (b *browser) googleRoundTrip(t *testing.T, h http.Handler, start, code string) url.Values {
	t.Helper()
	rec := b.get(t, h, start)
	require.Equal(t, http.StatusFound, rec.Code, rec.Body.String())
	consent, err := url.Parse(rec.Header().Get("Location"))
	require.NoError(t, err)
	state := consent.Query().Get("state")
	require.NotEmpty(t, state)

	rec = b.get(t, h, "/api/v1/oauth/google/callback?"+url.Values{"state": {state}, "code": {code}}.Encode())
	require.Equal(t, http.StatusFound, rec.Code, rec.Body.String())
	back, err := url.Parse(rec.Header().Get("Location"))
	require.NoError(t, err)
	params := back.Query()
	if back.Fragment != "" {
		frag, err := url.ParseQuery(back.Fragment)
		require.NoError(t, err)
		for k, v := range frag {
			params[k] = v
		}
	}
	return params
}

func googleStart(link string) string {
	q := url.Values{"redirect_uri": {"mitlist:///auth/callback"}}
	if link != "" {
		q.Set("link", link)
	}
	return "/api/v1/oauth/google?" + q.Encode()
}

func createGuestSession(t *testing.T, h http.Handler) (token, id string) {
	t.Helper()
	rec := execRequest(t, h, "POST", "/api/v1/auth/guest", map[string]any{}, "")
	requireStatus(t, rec, http.StatusCreated)
	var resp struct {
		AccessToken string `json:"access_token"`
		User        struct {
			ID string `json:"id"`
		} `json:"user"`
	}
	parseJSONResponse(t, rec, &resp)
	return resp.AccessToken, resp.User.ID
}

func mintLinkToken(t *testing.T, h http.Handler, guestToken string) string {
	t.Helper()
	rec := execRequest(t, h, "POST", "/api/v1/auth/oauth-link", nil, guestToken)
	requireStatus(t, rec, http.StatusCreated)
	var resp struct {
		LinkToken string `json:"link_token"`
	}
	parseJSONResponse(t, rec, &resp)
	require.NotEmpty(t, resp.LinkToken)
	return resp.LinkToken
}

type sessionResp struct {
	AccessToken string `json:"access_token"`
	User        struct {
		ID      string `json:"id"`
		Email   string `json:"email"`
		IsGuest bool   `json:"is_guest"`
	} `json:"user"`
}

// signInWithGoogle is a plain "Continue with Google" in a fresh browser,
// finished by the app cashing in its handoff.
func signInWithGoogle(t *testing.T, h http.Handler, code string) sessionResp {
	t.Helper()
	back := newBrowser().googleRoundTrip(t, h, googleStart(""), code)
	require.Empty(t, back.Get("error"))
	rec := execRequest(t, h, "POST", "/api/v1/oauth/handoff/exchange", map[string]string{"code": back.Get("handoff")}, "")
	requireStatus(t, rec, http.StatusOK)
	var s sessionResp
	parseJSONResponse(t, rec, &s)
	return s
}

func meIsGuest(t *testing.T, h http.Handler, token string) bool {
	t.Helper()
	rec := execRequest(t, h, "GET", "/api/v1/auth/me", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var me struct {
		IsGuest bool `json:"is_guest"`
	}
	parseJSONResponse(t, rec, &me)
	return me.IsGuest
}

// A guest's link URL opened in someone else's browser must not attach that
// person's Google account to the guest: the attacker (the guest) sends the
// victim a link, the victim signs in with Google, and from then on the
// victim's "Continue with Google" would open the attacker's account.
func TestOAuthLink_LinkURLOpenedByAnotherPersonDoesNotUpgradeTheGuest(t *testing.T) {
	clearTables(t)
	router := newOAuthFlowRouter(t, map[string]oauthclient.GoogleUser{
		"victim": {ID: "google-victim", Email: "victim@example.com", VerifiedEmail: true, GivenName: "Vic", FamilyName: "Tim"},
	})

	attackerToken, attackerID := createGuestSession(t, router)
	linkToken := mintLinkToken(t, router, attackerToken)

	// The victim opens the attacker's link and signs in with Google.
	back := newBrowser().googleRoundTrip(t, router, googleStart(linkToken), "victim")

	// Whatever the victim's browser was handed signs no one in to the
	// guest's account.
	if handoff := back.Get("handoff"); handoff != "" {
		rec := execRequest(t, router, "POST", "/api/v1/oauth/handoff/exchange", map[string]string{"code": handoff}, "")
		assert.NotEqual(t, http.StatusOK, rec.Code, "a link handoff must not be exchangeable without the guest's session: %s", rec.Body.String())
	}

	// The victim's own Google sign-in opens the victim's own account.
	victim := signInWithGoogle(t, router, "victim")
	assert.NotEqual(t, attackerID, victim.User.ID, "the victim's Google sign-in must not land in the attacker's account")
	assert.Equal(t, "victim@example.com", victim.User.Email)

	// And the attacker's account is still the guest it was.
	assert.True(t, meIsGuest(t, router, attackerToken), "the guest must not be upgraded by someone else's sign-in")
}

// A guest who backs out of "Link Google" and then taps "Continue with
// Google" in the same browser gets a sign-in: starting a plain sign-in drops
// the abandoned link.
func TestOAuthLink_PlainSignInAfterAnAbandonedLinkIsASignIn(t *testing.T) {
	clearTables(t)
	router := newOAuthFlowRouter(t, map[string]oauthclient.GoogleUser{
		"person": {ID: "google-person", Email: "person@example.com", VerifiedEmail: true, GivenName: "Per", FamilyName: "Son"},
	})

	guestToken, guestID := createGuestSession(t, router)
	b := newBrowser()
	// The link round-trip starts and is abandoned at Google's consent screen.
	rec := b.get(t, router, googleStart(mintLinkToken(t, router, guestToken)))
	require.Equal(t, http.StatusFound, rec.Code, rec.Body.String())

	back := b.googleRoundTrip(t, router, googleStart(""), "person")
	require.Empty(t, back.Get("error"))
	assert.Empty(t, back.Get("link"), "a plain sign-in must not come back as a guest upgrade")
	rec = execRequest(t, router, "POST", "/api/v1/oauth/handoff/exchange", map[string]string{"code": back.Get("handoff")}, "")
	requireStatus(t, rec, http.StatusOK)
	var signedIn sessionResp
	parseJSONResponse(t, rec, &signedIn)
	assert.NotEqual(t, guestID, signedIn.User.ID)
	assert.Equal(t, "person@example.com", signedIn.User.Email)
	assert.True(t, meIsGuest(t, router, guestToken), "the guest is left as it was")
}

// The app tells its own callback from a forged one by a value only it knows:
// whatever it passed as app_state when it started comes back with the
// handoff, and with an error.
func TestOAuth_CallbackCarriesBackTheAppState(t *testing.T) {
	clearTables(t)
	router := newOAuthFlowRouter(t, map[string]oauthclient.GoogleUser{
		"person": {ID: "google-person", Email: "person@example.com", VerifiedEmail: true},
	})
	start := "/api/v1/oauth/google?" + url.Values{
		"redirect_uri": {"mitlist:///auth/callback"},
		"app_state":    {"device-nonce-1"},
	}.Encode()

	back := newBrowser().googleRoundTrip(t, router, start, "person")
	require.NotEmpty(t, back.Get("handoff"))
	assert.Equal(t, "device-nonce-1", back.Get("app_state"))

	failed := newBrowser().googleRoundTrip(t, router, start, "unknown-account")
	require.NotEmpty(t, failed.Get("error"))
	assert.Equal(t, "device-nonce-1", failed.Get("app_state"))
}

// The guest who started the link finishes it from the app, with their own
// session; nobody else's session can finish it for them.
func TestOAuthLink_TheGuestWhoStartedItCompletesTheUpgrade(t *testing.T) {
	clearTables(t)
	router := newOAuthFlowRouter(t, map[string]oauthclient.GoogleUser{
		"guest": {ID: "google-guest", Email: "guest@example.com", VerifiedEmail: true, GivenName: "Gus", FamilyName: "Test"},
	})

	guestToken, guestID := createGuestSession(t, router)
	linkToken := mintLinkToken(t, router, guestToken)
	back := newBrowser().googleRoundTrip(t, router, googleStart(linkToken), "guest")
	require.Empty(t, back.Get("error"))
	require.Equal(t, "1", back.Get("link"))
	handoff := back.Get("handoff")
	require.NotEmpty(t, handoff)

	// Someone else's session cannot cash it in.
	other := createTestUser(t, "other@example.com", "Password123!")
	rec := execRequest(t, router, "POST", "/api/v1/auth/oauth-link/complete", map[string]string{"code": handoff}, generateTestToken(other.ID))
	assert.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())

	// The guest finishes the upgrade from the app.
	linkToken = mintLinkToken(t, router, guestToken)
	back = newBrowser().googleRoundTrip(t, router, googleStart(linkToken), "guest")
	require.Empty(t, back.Get("error"))
	rec = execRequest(t, router, "POST", "/api/v1/auth/oauth-link/complete", map[string]string{"code": back.Get("handoff")}, guestToken)
	requireStatus(t, rec, http.StatusOK)
	var upgraded sessionResp
	parseJSONResponse(t, rec, &upgraded)
	assert.Equal(t, guestID, upgraded.User.ID, "the guest's own account is upgraded in place")
	assert.False(t, upgraded.User.IsGuest)
	assert.Equal(t, "guest@example.com", upgraded.User.Email)

	// From now on Google signs in to that same account.
	again := signInWithGoogle(t, router, "guest")
	assert.Equal(t, guestID, again.User.ID)
}
