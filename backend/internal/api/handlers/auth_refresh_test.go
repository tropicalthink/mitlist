package handlers

import (
	"context"
	"net/http"
	"sync"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"
)

// refreshWith posts one refresh token and returns the status and, on success,
// the new access and refresh tokens.
func refreshWith(t *testing.T, router chi.Router, refresh string) (int, string, string) {
	t.Helper()
	rec := execRequest(t, router, "POST", "/api/v1/auth/token/refresh", map[string]any{"refresh_token": refresh}, "")
	if rec.Code != http.StatusOK {
		return rec.Code, "", ""
	}
	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	access, _ := resp["access_token"].(string)
	next, _ := resp["refresh_token"].(string)
	require.NotEmpty(t, access)
	require.NotEmpty(t, next)
	return rec.Code, access, next
}

func requireSignedIn(t *testing.T, router chi.Router, access string) {
	t.Helper()
	requireStatus(t, execRequest(t, router, "GET", "/api/v1/auth/me", nil, access), http.StatusOK)
}

// A refresh can commit on the server while its response is lost (a weak
// mobile network). The app still holds the old token, correctly, and retries
// with it: that retry must not sign the person out.
func TestAuth_Refresh_RetryAfterLostResponseKeepsSession(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "refresh-retry@example.com", "Password123!")
	_, first, err := testJWT.GenerateTokenPair(user.ID.String(), nil)
	require.NoError(t, err)

	code, _, _ := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code, "the refresh whose response is lost")

	code, access, next := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code, "the retry with the token the app still holds")
	requireSignedIn(t, router, access)

	code, access, _ = refreshWith(t, router, next)
	require.Equal(t, http.StatusOK, code, "the session the retry got keeps refreshing")
	requireSignedIn(t, router, access)
}

// Two browser tabs share one refresh cookie and refresh at the same moment.
// Both must stay signed in.
func TestAuth_Refresh_ConcurrentRefreshKeepsBothSignedIn(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "refresh-tabs@example.com", "Password123!")
	_, shared, err := testJWT.GenerateTokenPair(user.ID.String(), nil)
	require.NoError(t, err)

	type result struct {
		code    int
		access  string
		refresh string
	}
	results := make([]result, 2)
	start := make(chan struct{})
	var wg sync.WaitGroup
	for i := range results {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			code, access, refresh := refreshWith(t, router, shared)
			results[i] = result{code, access, refresh}
		}()
	}
	close(start)
	wg.Wait()

	codes := []int{results[0].code, results[1].code}
	require.Equal(t, []int{http.StatusOK, http.StatusOK}, codes, "both tabs' refreshes")
	for _, r := range results {
		requireSignedIn(t, router, r.access)
		code, _, _ := refreshWith(t, router, r.refresh)
		require.Equal(t, http.StatusOK, code, "each tab's new token keeps refreshing")
	}
}

// ageSessions moves every session timestamp of the user into the past, as if
// that much time had gone by since the tokens were issued and rotated.
func ageSessions(t *testing.T, userID any, interval string) {
	t.Helper()
	_, err := testDB.Exec(context.Background(), `
		UPDATE auth_sessions
		SET created_at = created_at - $2::interval, revoked_at = revoked_at - $2::interval
		WHERE user_id = $1
	`, userID, interval)
	require.NoError(t, err)
}

// The answer to a refresh was lost and the phone comes back hours later (a
// flight, the app killed): it still holds only the old token, and for a
// guest a sign-out would mean losing the household.
func TestAuth_Refresh_LateRetryAfterLostResponseKeepsSession(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "refresh-late-retry@example.com", "Password123!")
	_, first, err := testJWT.GenerateTokenPair(user.ID.String(), nil)
	require.NoError(t, err)

	code, _, _ := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code, "the refresh whose response is lost")
	ageSessions(t, user.ID, "10 hours")
	code, _, _ = refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code, "the late retry, its answer lost as well")
	ageSessions(t, user.ID, "10 hours")

	code, access, next := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code, "the next retry")
	requireSignedIn(t, router, access)
	code, _, _ = refreshWith(t, router, next)
	require.Equal(t, http.StatusOK, code, "the session it got keeps refreshing")
}

// When both the old token and the one that replaced it turn out to be held
// by someone, the token was copied: the whole family is revoked.
func TestAuth_Refresh_LateReuseWithLiveSuccessorRevokesFamily(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "refresh-late-replay@example.com", "Password123!")
	_, first, err := testJWT.GenerateTokenPair(user.ID.String(), nil)
	require.NoError(t, err)

	code, _, second := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code)
	ageSessions(t, user.ID, "10 minutes")

	code, _, copied := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code, "not to be told from a lost response yet")
	code, _, _ = refreshWith(t, router, second)
	require.Equal(t, http.StatusUnauthorized, code, "the second holder shows up")
	code, _, _ = refreshWith(t, router, copied)
	require.Equal(t, http.StatusUnauthorized, code, "the family is revoked")
}

// A token two rotations old is never a retry, however recent.
func TestAuth_Refresh_ReuseOfOlderTokenRevokesFamily(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "refresh-old-replay@example.com", "Password123!")
	_, first, err := testJWT.GenerateTokenPair(user.ID.String(), nil)
	require.NoError(t, err)

	code, _, second := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code)
	code, _, third := refreshWith(t, router, second)
	require.Equal(t, http.StatusOK, code)

	code, _, _ = refreshWith(t, router, first)
	require.Equal(t, http.StatusUnauthorized, code, "the replay of the oldest token")
	code, _, _ = refreshWith(t, router, third)
	require.Equal(t, http.StatusUnauthorized, code, "the family is revoked")
}

// Signing out ends the session for a retry too.
func TestAuth_Refresh_RetryAfterSignOutIsRefused(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "refresh-signed-out@example.com", "Password123!")
	_, first, err := testJWT.GenerateTokenPair(user.ID.String(), nil)
	require.NoError(t, err)

	code, access, second := refreshWith(t, router, first)
	require.Equal(t, http.StatusOK, code)
	requireStatus(t, execRequest(t, router, "POST", "/api/v1/auth/logout", map[string]any{"refresh_token": second}, access), http.StatusNoContent)

	code, _, _ = refreshWith(t, router, first)
	require.Equal(t, http.StatusUnauthorized, code, "a retry of the pre-sign-out token")
}
