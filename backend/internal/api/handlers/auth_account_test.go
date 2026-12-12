package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A guest who types one name ("Sam") has no last name; the app sends it
// empty, as a sign-up with one name does, and the account is made.
func TestAuth_GuestConvertsWithAOneWordName(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)

	rec := execRequest(t, router, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusCreated)
	var guest map[string]any
	parseJSONResponse(t, rec, &guest)

	rec = execRequest(t, router, "POST", "/api/v1/auth/guest/convert", map[string]any{
		"email": "sam@example.com", "password": "GuestPass1!", "first_name": "Sam", "last_name": "",
	}, guest["access_token"].(string))
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, router, "POST", "/api/v1/auth/verify-email",
		map[string]any{"token": ms.verificationCodeFor(t, "sam@example.com")}, "")
	requireStatus(t, rec, http.StatusOK)
	var session map[string]any
	parseJSONResponse(t, rec, &session)
	upgraded := session["user"].(map[string]any)
	assert.Equal(t, false, upgraded["is_guest"])
	assert.Equal(t, "Sam", upgraded["first_name"])
	assert.Equal(t, "", upgraded["last_name"])
}

// Renaming yourself to one word clears the last name.
func TestAuth_RenameToOneWordName(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "rename@example.com", "Password123!")
	token := generateTestToken(user.ID)

	rec := execRequest(t, router, "PATCH", "/api/v1/auth/me",
		map[string]any{"first_name": "Sam", "last_name": ""}, token)
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, router, "GET", "/api/v1/auth/me", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var me map[string]any
	parseJSONResponse(t, rec, &me)
	assert.Equal(t, "Sam", me["first_name"])
	assert.Equal(t, "", me["last_name"])
}

// An account made by a Google or Apple sign-in has no password to change;
// /auth/me says so, and says so for an account that has one.
func TestAuth_GetMeSaysWhetherTheAccountHasAPassword(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	withPassword := createTestUser(t, "password@example.com", "Password123!")
	oauthOnly := &models.User{
		ID: uuid.New(), Email: "oauth@example.com", FirstName: "O", LastName: "Auth",
		IsActive: true, IsVerified: true,
	}
	require.NoError(t, newTestUserRepo().Create(context.Background(), oauthOnly))

	for _, tc := range []struct {
		user *models.User
		want bool
	}{{withPassword, true}, {oauthOnly, false}} {
		rec := execRequest(t, router, "GET", "/api/v1/auth/me", nil, generateTestToken(tc.user.ID))
		requireStatus(t, rec, http.StatusOK)
		var me map[string]any
		parseJSONResponse(t, rec, &me)
		assert.Equal(t, tc.want, me["has_password"], tc.user.Email)
	}
}

// webSignIn signs in on the web and returns the access token and the refresh
// cookie the browser now holds.
func webSignIn(t *testing.T, router chi.Router, email, password string, remember bool) (string, *http.Cookie) {
	t.Helper()
	req := buildRequest(t, "POST", "/api/v1/auth/login",
		map[string]any{"email": email, "password": password, "remember_me": remember}, "")
	req.Header.Set("X-Mitlist-Client", "web")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	return resp["access_token"].(string), webRefreshCookie(t, rec)
}

// Changing your password on the web replaces the session; the new one keeps
// the Remember me choice the old one was signed in with.
func TestAuth_WebPasswordChangeKeepsRememberMe(t *testing.T) {
	for _, remember := range []bool{true, false} {
		clearTables(t)
		router, _ := newAuthRouter(t)
		createTestUser(t, "change@example.com", "Password123!")
		access, cookie := webSignIn(t, router, "change@example.com", "Password123!", remember)

		req := buildRequest(t, "POST", "/api/v1/auth/change-password",
			map[string]any{"old_password": "Password123!", "new_password": "Password456!"}, access)
		req.Header.Set("X-Mitlist-Client", "web")
		req.AddCookie(&http.Cookie{Name: cookie.Name, Value: cookie.Value})
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)
		requireStatus(t, rec, http.StatusOK)

		if remember {
			requireOutlivesBrowser(t, webRefreshCookie(t, rec), "password change")
		} else {
			requireEndsWithBrowser(t, webRefreshCookie(t, rec), "password change")
		}
	}
}

// A password reset signs the person in; on the web the session keeps the
// Remember me they ticked on the sign-in screen.
func TestAuth_WebPasswordResetHonoursRememberMe(t *testing.T) {
	for _, remember := range []bool{true, false} {
		clearTables(t)
		router, _, ms := newAuthRouterWithMail(t)
		createTestUser(t, "reset-web@example.com", "OldPassword123!")
		rec := execRequest(t, router, "POST", "/api/v1/auth/password-reset",
			map[string]any{"email": "reset-web@example.com"}, "")
		requireStatus(t, rec, http.StatusAccepted)

		rec = webPost(t, router, "/api/v1/auth/password-reset/confirm", map[string]any{
			"token": ms.resetCodeFor(t, "reset-web@example.com"), "new_password": "NewPassword456!", "remember_me": remember,
		})
		requireStatus(t, rec, http.StatusOK)
		if remember {
			requireOutlivesBrowser(t, webRefreshCookie(t, rec), "password reset")
		} else {
			requireEndsWithBrowser(t, webRefreshCookie(t, rec), "password reset")
		}
	}
}

// Joining by name with one word ("Sam") shows "Sam" to the household. The
// app sends only the first name for one word (an app before 2026-12-12
// always does), so before, the guest's generated English last name stayed
// and every housemate saw "Sam Guest", in every language.
func TestAuth_GuestNamedWithOneWordIsThatName(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)

	rec := execRequest(t, router, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusCreated)
	var guest map[string]any
	parseJSONResponse(t, rec, &guest)
	token := guest["access_token"].(string)

	rec = execRequest(t, router, "PATCH", "/api/v1/auth/me", map[string]any{"first_name": "Sam"}, token)
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, router, "GET", "/api/v1/auth/me", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var me map[string]any
	parseJSONResponse(t, rec, &me)
	assert.Equal(t, "Sam", me["first_name"])
	assert.Equal(t, "", me["last_name"])
}
