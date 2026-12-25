package handlers

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// Every guest let in or turned away is counted, by the way they came, so
// that "nobody gets in this way" is noticed. (One turned away counts after
// ten minutes, unless they got in meanwhile: internal/watch tests that.)
func TestWaysInAreCounted(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	counted := func() map[string][2]int {
		watch.NewWatcher(testDB, watch.NewBoard(), watch.HereGates(), nil).Step(ctx)
		rows, err := testDB.Query(ctx, "SELECT gate, sum(passed)::int, sum(failed)::int FROM gate_counts GROUP BY gate")
		require.NoError(t, err)
		defer rows.Close()
		out := map[string][2]int{}
		for rows.Next() {
			var gate string
			var n [2]int
			require.NoError(t, rows.Scan(&gate, &n[0], &n[1]))
			out[gate] = n
		}
		return out
	}
	router, _, _ := newAuthRouterWithConfig(t, testCfg)
	guest := func(origin string) int {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/guest", nil)
		req.Header.Set("X-Mitlist-Install-ID", uuid.NewString())
		if origin != "" {
			req.Header.Set("Origin", origin)
		}
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)
		return rec.Code
	}
	before := counted()
	require.Equal(t, http.StatusCreated, guest("https://app.example.org"))
	require.Equal(t, http.StatusCreated, guest(""))
	after := counted()
	require.Equal(t, 1, after["guest_web"][0]-before["guest_web"][0])
	require.Equal(t, 1, after["guest_phone"][0]-before["guest_phone"][0])
}

// What a provider's failure looks like inside stays in the log; a refusal of
// ours still says why.
func TestOAuthRefusalKeepsTheInsideIn(t *testing.T) {
	r := httptest.NewRequest(http.MethodGet, "/", nil)
	require.Equal(t, "the sign-in could not be completed; try again",
		oauthRefusal(r, "google", errors.New("oauth2: invalid_client secret-ish detail")))
	require.Equal(t, "this address is taken", oauthRefusal(r, "google", &api.ConflictError{Message: "this address is taken"}))
}

func TestProvidersSayWhenNoEmailCanGoOut(t *testing.T) {
	h := NewOAuthHandler(&config.Config{PasswordAuthEnabled: true, SMTPHost: "mail.example.org"}, nil)
	down := false
	h.SetEmailDown(func() bool { return down })
	ask := func() string {
		rec := httptest.NewRecorder()
		h.GetProviders(rec, httptest.NewRequest("GET", "/x", nil))
		return rec.Body.String()
	}
	require.NotContains(t, ask(), "email_down")
	down = true
	require.Contains(t, ask(), `"email_down":true`)
}

// While no email can go out, everything that needs one says so, and says the
// same whoever the address belongs to.
func TestEveryAddressHearsThatEmailIsDown(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const known, unknown = "known@example.com", "unknown@example.com"
	status, body := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": known, "password": "KnownPass1!"})
	require.Equal(t, http.StatusAccepted, status)
	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": ms.verificationCodeFor(t, known)}, claimRef(t, body)))
	require.Equal(t, http.StatusOK, status)

	testEmailDown.Store(true)
	defer testEmailDown.Store(false)
	for path, extra := range map[string]map[string]any{
		"/api/v1/auth/register":            {"password": "SomePass1!"},
		"/api/v1/auth/verify-email/resend": {},
		"/api/v1/auth/password-reset":      {},
	} {
		var answers []map[string]any
		for _, email := range []string{known, unknown} {
			extra["email"] = email
			status, body := postJSON(t, router, path, extra)
			require.Equal(t, http.StatusServiceUnavailable, status, path)
			require.Equal(t, "email_unavailable", body["error"], path)
			require.Equal(t, "right_now", body["reason"], path)
			answers = append(answers, body)
		}
		require.Equal(t, answers[0], answers[1], path)
	}
}

// The owner's numbers: what happened today, by kind and outcome.
func TestTheDayIsCounted(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	counted := func() map[string]int {
		watch.NewWatcher(testDB, watch.NewBoard(), nil, nil).Step(ctx)
		rows, err := testDB.Query(ctx, "SELECT what || ' ' || outcome, sum(count)::int FROM daily_counts GROUP BY 1")
		require.NoError(t, err)
		defer rows.Close()
		out := map[string]int{}
		for rows.Next() {
			var what string
			var n int
			require.NoError(t, rows.Scan(&what, &n))
			out[what] = n
		}
		return out
	}
	before := counted()
	router, _, ms := newAuthRouterWithMail(t)
	status, body := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": "a@example.com", "password": "SomePass1!"})
	require.Equal(t, http.StatusAccepted, status)
	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": ms.verificationCodeFor(t, "a@example.com")}, claimRef(t, body)))
	require.Equal(t, http.StatusOK, status)
	for _, password := range []string{"SomePass1!", "WrongPass1!"} {
		postJSON(t, router, "/api/v1/auth/login", map[string]any{"email": "a@example.com", "password": password})
	}
	status, _ = postJSON(t, router, "/api/v1/auth/guest", map[string]any{})
	require.Equal(t, http.StatusCreated, status)
	after := counted()
	for _, what := range []string{
		"signup begun", "signup proven", "email_signup_code sent", "signin_password ok", "signin_password failed", "guest_phone let_in",
	} {
		require.Equal(t, 1, after[what]-before[what], "%s: %v", what, after)
	}
}
