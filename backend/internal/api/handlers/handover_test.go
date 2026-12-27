package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services"
)

func newHandoverRouter(t *testing.T) chi.Router {
	t.Helper()
	clearTables(t)
	_, h := newAuthRouter(t)
	auth := newTestAuthRepo()
	h.SetHandover(services.NewHandoverService(auth, testJWT, services.NewInviteGuessGuard(auth, 3, 100).Of("handover-guess"), "secret"))
	r := chi.NewRouter()
	r.Route("/api/v1", h.RegisterRoutes)
	return r
}

type handoverSession struct {
	id, access, refresh, name string
	guest                     bool
}

func post(t *testing.T, r http.Handler, path string, body any, token string, want int) map[string]any {
	t.Helper()
	rec := execRequest(t, r, "POST", "/api/v1/auth"+path, body, token)
	require.Equal(t, want, rec.Code, "%s: %s", path, rec.Body.String())
	var out map[string]any
	if rec.Body.Len() > 0 {
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &out))
	}
	return out
}

func sessionOf(t *testing.T, m map[string]any) handoverSession {
	t.Helper()
	user := m["user"].(map[string]any)
	refresh, _ := m["refresh_token"].(string)
	return handoverSession{id: user["id"].(string), access: m["access_token"].(string), refresh: refresh,
		name: user["first_name"].(string), guest: user["is_guest"].(bool)}
}

// Sam joined as a guest in a browser and installs the app: the app is Sam,
// not a stranger, and the browser stays signed in.
func TestHandover_AGuestGoesOnAsTheSamePersonOnAnotherDevice(t *testing.T) {
	r := newHandoverRouter(t)
	browser := sessionOf(t, post(t, r, "/guest", map[string]any{"first_name": "Sam"}, "", http.StatusCreated))
	createGroceryTestGroup(t, uuid.MustParse(browser.id), "Flat 3B")

	made := post(t, r, "/handover", nil, browser.access, http.StatusCreated)
	code := made["code"].(string)
	require.Regexp(t, regexp.MustCompile("^[A-Z2-9]{4}-[A-Z2-9]{4}$"), code)
	require.Equal(t, false, post(t, r, "/handover/taken", map[string]any{"code": code}, browser.access, http.StatusOK)["taken"])

	// Looking says who it is, and spends nothing; typed by hand is as good.
	for _, typed := range []string{code, strings.ToLower(strings.ReplaceAll(code, "-", " "))} {
		seen := post(t, r, "/handover/look", map[string]any{"code": typed}, "", http.StatusOK)
		require.Equal(t, map[string]any{"user_id": browser.id, "name": "Sam", "is_guest": true, "households": []any{"Flat 3B"}}, seen)
	}

	app := sessionOf(t, post(t, r, "/handover/take", map[string]any{"code": code}, "", http.StatusOK))
	require.Equal(t, browser.id, app.id)
	require.True(t, app.guest)
	require.Equal(t, http.StatusOK, execRequest(t, r, "GET", "/api/v1/auth/me", nil, app.access).Code)
	require.Equal(t, http.StatusOK, execRequest(t, r, "GET", "/api/v1/auth/me", nil, browser.access).Code)
	require.Equal(t, true, post(t, r, "/handover/taken", map[string]any{"code": code}, browser.access, http.StatusOK)["taken"])

	// Once is once.
	post(t, r, "/handover/look", map[string]any{"code": code}, "", http.StatusNotFound)
	post(t, r, "/handover/take", map[string]any{"code": code}, "", http.StatusNotFound)
}

// A browser that takes over a guest keeps them past its closing, as the one
// they came from does: a guest has nothing else to come back with.
func TestHandover_ABrowserKeepsTheGuestItTookOver(t *testing.T) {
	r := newHandoverRouter(t)
	phone := sessionOf(t, post(t, r, "/guest", map[string]any{"first_name": "Sam"}, "", http.StatusCreated))
	code := post(t, r, "/handover", nil, phone.access, http.StatusCreated)["code"]

	req := buildRequest(t, "POST", "/api/v1/auth/handover/take", map[string]any{"code": code}, "")
	req.Header.Set("X-Mitlist-Client", "web")
	rec := httptest.NewRecorder()
	r.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	requireOutlivesBrowser(t, webRefreshCookie(t, rec), "hand-over")
	require.NotContains(t, rec.Body.String(), "refresh_token")
}

func TestHandover_ACodeEndsWithTimeSignOutAndTheAccount(t *testing.T) {
	r := newHandoverRouter(t)
	ctx := context.Background()
	one := func() (handoverSession, map[string]any) {
		s := sessionOf(t, post(t, r, "/guest", nil, "", http.StatusCreated))
		_, err := testDB.Exec(ctx, "DELETE FROM auth_login_limits")
		require.NoError(t, err)
		return s, map[string]any{"code": post(t, r, "/handover", nil, s.access, http.StatusCreated)["code"]}
	}

	_, code := one()
	_, err := testDB.Exec(ctx, "UPDATE oauth_handoffs SET expires_at = NOW() - INTERVAL '1 second'")
	require.NoError(t, err)
	post(t, r, "/handover/take", code, "", http.StatusNotFound)

	s, code := one()
	post(t, r, "/logout", map[string]any{"refresh_token": s.refresh}, s.access, http.StatusNoContent)
	post(t, r, "/handover/take", code, "", http.StatusNotFound)

	s, code = one()
	_, err = testDB.Exec(ctx, "UPDATE users SET is_active = FALSE WHERE id = $1", s.id)
	require.NoError(t, err)
	post(t, r, "/handover/take", code, "", http.StatusNotFound)
}

// Whoever tries codes is held back after a few that open nothing, also from
// one that would.
func TestHandover_GuessesAreCounted(t *testing.T) {
	r := newHandoverRouter(t)
	s := sessionOf(t, post(t, r, "/guest", nil, "", http.StatusCreated))
	code := post(t, r, "/handover", nil, s.access, http.StatusCreated)["code"]
	for _, wrong := range []string{"AAAA-AAAA", "BBBB-BBBB", "CCCC-CCCC"} {
		post(t, r, "/handover/look", map[string]any{"code": wrong}, "", http.StatusNotFound)
	}
	post(t, r, "/handover/look", map[string]any{"code": code}, "", http.StatusTooManyRequests)
	post(t, r, "/handover/take", map[string]any{"code": code}, "", http.StatusTooManyRequests)
	// What cannot be a code is none, and is not counted.
	post(t, r, "/handover/look", map[string]any{"code": "HAPPY-OTTER-1234567890123"}, "", http.StatusNotFound)
}

func TestHandover_NobodyElseHearsOfACode(t *testing.T) {
	r := newHandoverRouter(t)
	s := sessionOf(t, post(t, r, "/guest", nil, "", http.StatusCreated))
	other := sessionOf(t, post(t, r, "/guest", nil, "", http.StatusCreated))
	code := post(t, r, "/handover", nil, s.access, http.StatusCreated)["code"].(string)
	post(t, r, "/handover/taken", map[string]any{"code": code}, other.access, http.StatusNotFound)
	post(t, r, "/handover", nil, "", http.StatusUnauthorized)

	var kept string
	require.NoError(t, testDB.QueryRow(context.Background(), "SELECT code_hash FROM oauth_handoffs WHERE user_id = $1", s.id).Scan(&kept))
	require.NotContains(t, kept, strings.ReplaceAll(code, "-", ""))
}

// "That was not me": every other device is out at once, this one stays.
func TestHandover_SignOutOthers(t *testing.T) {
	r := newHandoverRouter(t)
	mine := sessionOf(t, post(t, r, "/guest", map[string]any{"first_name": "Sam"}, "", http.StatusCreated))
	take := func() handoverSession {
		code := post(t, r, "/handover", nil, mine.access, http.StatusCreated)["code"]
		return sessionOf(t, post(t, r, "/handover/take", map[string]any{"code": code}, "", http.StatusOK))
	}
	theirs := take()
	waiting := post(t, r, "/handover", nil, mine.access, http.StatusCreated)["code"]

	post(t, r, "/sign-out-others", map[string]any{}, mine.access, http.StatusBadRequest)
	post(t, r, "/sign-out-others", map[string]any{"refresh_token": mine.refresh}, mine.access, http.StatusNoContent)

	require.Equal(t, http.StatusUnauthorized, execRequest(t, r, "GET", "/api/v1/auth/me", nil, theirs.access).Code)
	post(t, r, "/token/refresh", map[string]any{"refresh_token": theirs.refresh}, "", http.StatusUnauthorized)
	post(t, r, "/handover/take", map[string]any{"code": waiting}, "", http.StatusNotFound)
	again := post(t, r, "/token/refresh", map[string]any{"refresh_token": mine.refresh}, "", http.StatusOK)
	require.Equal(t, http.StatusOK, execRequest(t, r, "GET", "/api/v1/auth/me", nil, again["access_token"].(string)).Code)
}
