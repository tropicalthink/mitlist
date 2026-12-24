package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/selfhost"
	"github.com/mitlist-app/mitlist/internal/services"
)

// Only the person who runs the server learns how it is; a housemate, a guest
// and a widget get the answer of a route that does not exist.
func TestServerStatusIsTheOwnersAlone(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	owner := createTestUser(t, "owner@example.com", "password123")
	other := createTestUser(t, "other@example.com", "password123")
	_, err := testDB.Exec(ctx, "UPDATE users SET created_at = $1 WHERE id = $2", time.Now().Add(-time.Hour), owner.ID)
	require.NoError(t, err)

	cfg := *testCfg
	cfg.FrontendURL = "http://127.0.0.1:1"
	router := func(wrap func(http.Handler) http.Handler) http.Handler {
		r := chi.NewRouter()
		r.Use(testAuthMiddleware)
		if wrap != nil {
			r.Use(wrap)
		}
		NewServerStatusHandler(selfhost.New(&cfg, "1.2.0"), testDB).RegisterRoutes(r)
		return r
	}
	app := router(nil)

	rec := execRequest(t, app, "GET", "/server/status", nil, generateTestToken(owner.ID))
	requireStatus(t, rec, http.StatusOK)
	var got serverStatusResponse
	parseJSONResponse(t, rec, &got)
	require.NotEmpty(t, got.Checks)

	require.Equal(t, http.StatusUnauthorized, execRequest(t, app, "GET", "/server/status", nil, "").Code)
	for _, call := range [][2]string{{"GET", "/server/status"}, {"POST", "/server/backups"}} {
		rec := execRequest(t, app, call[0], call[1], nil, generateTestToken(other.ID))
		requireStatus(t, rec, http.StatusNotFound)
		require.NotContains(t, rec.Body.String(), "127.0.0.1")
	}
	widget := router(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			next.ServeHTTP(w, r.WithContext(middleware.WithIntegrationCredential(r.Context(), &services.CredentialIdentity{})))
		})
	})
	requireStatus(t, execRequest(t, widget, "GET", "/server/status", nil, generateTestToken(owner.ID)), http.StatusNotFound)

	// No backups folder: the button says why instead of failing quietly.
	rec = execRequest(t, app, "POST", "/server/backups", nil, generateTestToken(owner.ID))
	requireStatus(t, rec, http.StatusConflict)

	// Someone else can be named; an owner who is gone passes nothing on.
	cfg.ServerOwnerEmail = "OTHER@example.com"
	requireStatus(t, execRequest(t, router(nil), "GET", "/server/status", nil, generateTestToken(other.ID)), http.StatusOK)
	cfg.ServerOwnerEmail = ""
	_, err = testDB.Exec(ctx, "UPDATE users SET deleted_at = now() WHERE id = $1", owner.ID)
	require.NoError(t, err)
	requireStatus(t, execRequest(t, router(nil), "GET", "/server/status", nil, generateTestToken(other.ID)), http.StatusNotFound)
}

func TestProvidersSayServerStatusOnlyWhenItIsOn(t *testing.T) {
	for _, on := range []bool{false, true} {
		cfg := *testCfg
		cfg.ServerStatus = on
		h := NewOAuthHandler(&cfg, nil)
		rec := httptest.NewRecorder()
		h.GetProviders(rec, httptest.NewRequest("GET", "/x", nil))
		if on {
			require.Contains(t, rec.Body.String(), `"server_status":true`)
		} else {
			require.NotContains(t, rec.Body.String(), "server_status")
		}
	}
}
