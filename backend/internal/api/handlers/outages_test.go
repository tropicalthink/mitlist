package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/require"
)

// Monitoring learns from one address whether anything is down; without the
// admin's name and password it learns nothing.
func TestOutagesForMonitoring(t *testing.T) {
	ctx := context.Background()
	clear := func() {
		_, err := testDB.Exec(ctx, "TRUNCATE outages, service_states")
		require.NoError(t, err)
	}
	clear()
	t.Cleanup(clear)
	t.Setenv("DEBUG_ALLOWLIST", "")
	t.Setenv("ADMIN_USER", "")
	t.Setenv("ADMIN_PASS", "")
	h := AdminGuard(NewOutagesHandler(testDB))
	ask := func(user string) (int, outagesResponse, string) {
		req := httptest.NewRequest(http.MethodGet, "/internal/outages", nil)
		if user != "" {
			req.SetBasicAuth(user, "secret")
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		var out outagesResponse
		if rec.Code != http.StatusUnauthorized {
			parseJSONResponse(t, rec, &out)
		}
		return rec.Code, out, rec.Body.String()
	}
	_, err := testDB.Exec(ctx, "INSERT INTO outages (service, kind) VALUES ('mail_ses', 'credentials')")
	require.NoError(t, err)
	code, _, body := ask("ops")
	require.Equal(t, http.StatusUnauthorized, code, "closed until ADMIN_USER and ADMIN_PASS are set")
	require.NotContains(t, body, "mail")

	t.Setenv("ADMIN_USER", "ops")
	t.Setenv("ADMIN_PASS", "secret")
	code, out, _ := ask("ops")
	require.Equal(t, http.StatusServiceUnavailable, code)
	require.Equal(t, "unwatched", out.Status, "no server has looked")

	_, err = testDB.Exec(ctx, "INSERT INTO service_states (node, service, down, kind, seen_at) VALUES (gen_random_uuid(), 'mail_ses', true, 'credentials', now())")
	require.NoError(t, err)
	code, out, _ = ask("ops")
	require.Equal(t, http.StatusServiceUnavailable, code)
	require.Equal(t, "down", out.Status)
	require.Len(t, out.Down, 1)
	require.Equal(t, "email through Amazon SES: our key, secret or password is not accepted", out.Down[0].What)
	require.False(t, out.Down[0].Answering)

	// Exchange rates are missed by few: told, and no alarm.
	_, err = testDB.Exec(ctx, "UPDATE outages SET service = 'fx_rates'")
	require.NoError(t, err)
	code, out, _ = ask("ops")
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, "ok", out.Status)
	require.True(t, out.Down[0].Minor)

	_, err = testDB.Exec(ctx, "UPDATE outages SET closed_at = now()")
	require.NoError(t, err)
	code, out, _ = ask("ops")
	require.Equal(t, http.StatusOK, code)
	require.Empty(t, out.Down)
}
