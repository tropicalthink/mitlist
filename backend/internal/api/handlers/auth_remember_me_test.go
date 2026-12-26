package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/golang-jwt/jwt/v5"
	"github.com/stretchr/testify/require"

	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
)

// webRefreshCookie is the refresh cookie a web response set.
func webRefreshCookie(t *testing.T, rec *httptest.ResponseRecorder) *http.Cookie {
	t.Helper()
	for _, c := range rec.Result().Cookies() {
		if c.Name == refreshCookieName && c.Value != "" {
			return c
		}
	}
	t.Fatalf("no refresh cookie set; body: %s", rec.Body.String())
	return nil
}

func webLogin(t *testing.T, router chi.Router, body map[string]any) *http.Cookie {
	t.Helper()
	req := buildRequest(t, "POST", "/api/v1/auth/login", body, "")
	req.Header.Set("X-Mitlist-Client", "web")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	return webRefreshCookie(t, rec)
}

func webRefresh(t *testing.T, router chi.Router, cookie *http.Cookie) *http.Cookie {
	t.Helper()
	req := buildRequest(t, "POST", "/api/v1/auth/token/refresh", map[string]any{}, "")
	req.Header.Set("X-Mitlist-Client", "web")
	req.AddCookie(&http.Cookie{Name: cookie.Name, Value: cookie.Value})
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	return webRefreshCookie(t, rec)
}

// requireOutlivesBrowser checks the cookie persists across a browser restart
// for about the refresh token's lifetime (a year), and no longer.
func requireOutlivesBrowser(t *testing.T, c *http.Cookie, what string) {
	t.Helper()
	require.Positive(t, c.MaxAge, "%s: a persistent cookie", what)
	lifetime := time.Duration(c.MaxAge) * time.Second
	require.Greater(t, lifetime, 364*24*time.Hour, what)
	require.LessOrEqual(t, lifetime, 365*24*time.Hour, "%s: bounded by the refresh lifetime", what)
}

func requireEndsWithBrowser(t *testing.T, c *http.Cookie, what string) {
	t.Helper()
	require.Zero(t, c.MaxAge, "%s: a session cookie", what)
	require.True(t, c.Expires.IsZero(), "%s: a session cookie", what)
}

// A household that skips a week finds itself signed in; a browser that was
// told not to remember does not.
func TestAuth_OnlyABrowserNotAskedToRememberLapsesAfterAWeek(t *testing.T) {
	issued := time.Date(2026, 7, 1, 9, 0, 0, 0, time.UTC)
	claims := func(remember bool, roles ...string) *jwtservice.Claims {
		return &jwtservice.Claims{Remember: remember, Roles: roles, RegisteredClaims: jwt.RegisteredClaims{IssuedAt: jwt.NewNumericDate(issued)}}
	}
	week, later := issued.Add(7*24*time.Hour), issued.Add(8*24*time.Hour)
	require.False(t, lapsed(claims(false, "user"), week))
	require.True(t, lapsed(claims(false, "user"), later))
	require.False(t, lapsed(claims(true, "user"), later))
	require.False(t, lapsed(claims(false, "guest"), later))
}

func TestAuth_WebRememberMeKeepsTheSessionAcrossBrowserRestarts(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	createTestUser(t, "remembered@example.com", "Password123!")

	cookie := webLogin(t, router, map[string]any{
		"email": "remembered@example.com", "password": "Password123!", "remember_me": true,
	})
	requireOutlivesBrowser(t, cookie, "login")
	requireOutlivesBrowser(t, webRefresh(t, router, cookie), "refresh")
}

func TestAuth_WebWithoutRememberMeEndsWithTheBrowser(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	createTestUser(t, "not-remembered@example.com", "Password123!")

	for _, body := range []map[string]any{
		{"email": "not-remembered@example.com", "password": "Password123!", "remember_me": false},
		// An app from before the choice was sent.
		{"email": "not-remembered@example.com", "password": "Password123!"},
	} {
		cookie := webLogin(t, router, body)
		requireEndsWithBrowser(t, cookie, "login")
		requireEndsWithBrowser(t, webRefresh(t, router, cookie), "refresh")
	}
}

// Remember me is the person's choice however they sign in: a sign-up the
// server completes at once (no email provider) and an emailed code keep the
// web session across browser restarts too.
func TestAuth_WebRememberMeHoldsForSignUpAndEmailedCodes(t *testing.T) {
	clearTables(t)
	open, openH := newAuthRouter(t)
	openH.userService.SetEmailConfigured(false)
	rec := webPost(t, open, "/api/v1/auth/register", map[string]any{
		"email": "remember-signup@example.com", "password": "Password123!", "remember_me": true,
	})
	requireStatus(t, rec, http.StatusCreated)
	requireOutlivesBrowser(t, webRefreshCookie(t, rec), "sign-up")

	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	rec = webPost(t, router, "/api/v1/auth/register", map[string]any{
		"email": "remember-code@example.com", "password": "Password123!",
	})
	requireStatus(t, rec, http.StatusAccepted)
	var pending map[string]any
	parseJSONResponse(t, rec, &pending)
	rec = webPost(t, router, "/api/v1/auth/verify-email", map[string]any{
		"token": ms.verificationCodeFor(t, "remember-code@example.com"), "claim": claimRef(t, pending), "remember_me": true,
	})
	requireStatus(t, rec, http.StatusOK)
	requireOutlivesBrowser(t, webRefreshCookie(t, rec), "emailed code")
}

func webPost(t *testing.T, router chi.Router, path string, body map[string]any) *httptest.ResponseRecorder {
	t.Helper()
	req := buildRequest(t, "POST", path, body, "")
	req.Header.Set("X-Mitlist-Client", "web")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	return rec
}

// A guest has no email or password: when the cookie ended with the browser,
// closing it lost the account and the household for good. A session made
// before this was fixed is kept from its next refresh on.
func TestAuth_WebGuestStaysSignedInWhenTheBrowserCloses(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)

	rec := webPost(t, router, "/api/v1/auth/guest", map[string]any{})
	requireStatus(t, rec, http.StatusCreated)
	cookie := webRefreshCookie(t, rec)
	require.Greater(t, cookie.MaxAge, int((6 * 24 * time.Hour).Seconds()), "a new guest's cookie outlives the browser")
	require.Greater(t, webRefresh(t, router, cookie).MaxAge, int((6 * 24 * time.Hour).Seconds()), "and so does its successor")
}

// Saving a guest's account must not sign them out at the next browser start.
func TestAuth_WebGuestUpgradeKeepsTheSessionAcrossBrowserRestarts(t *testing.T) {
	clearTables(t)
	router, _, _ := newAuthRouterWithoutEmail(t)
	rec := webPost(t, router, "/api/v1/auth/guest", map[string]any{})
	requireStatus(t, rec, http.StatusCreated)
	guest := webRefreshCookie(t, rec)
	var resp map[string]any
	parseJSONResponse(t, rec, &resp)

	req := buildRequest(t, "POST", "/api/v1/auth/guest/convert", map[string]any{
		"email": "kept@example.com", "password": "Password123!", "first_name": "Sam", "last_name": "Otter",
	}, resp["access_token"].(string))
	req.Header.Set("X-Mitlist-Client", "web")
	req.AddCookie(&http.Cookie{Name: guest.Name, Value: guest.Value})
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	requireOutlivesBrowser(t, webRefreshCookie(t, rec), "guest upgrade")
}
