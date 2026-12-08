package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"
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
// for about the refresh token's lifetime (7 days), and no longer.
func requireOutlivesBrowser(t *testing.T, c *http.Cookie, what string) {
	t.Helper()
	require.Positive(t, c.MaxAge, "%s: a persistent cookie", what)
	lifetime := time.Duration(c.MaxAge) * time.Second
	require.Greater(t, lifetime, 6*24*time.Hour, what)
	require.LessOrEqual(t, lifetime, 7*24*time.Hour, "%s: bounded by the refresh lifetime", what)
}

func requireEndsWithBrowser(t *testing.T, c *http.Cookie, what string) {
	t.Helper()
	require.Zero(t, c.MaxAge, "%s: a session cookie", what)
	require.True(t, c.Expires.IsZero(), "%s: a session cookie", what)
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
