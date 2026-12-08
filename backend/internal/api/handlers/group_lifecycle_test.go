package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func createGroupViaAPI(t *testing.T, router http.Handler, token, name string) uuid.UUID {
	t.Helper()
	rec := execRequest(t, router, "POST", "/api/v1/groups", map[string]any{"name": name}, token)
	requireStatus(t, rec, http.StatusCreated)
	var g models.Group
	parseJSONResponse(t, rec, &g)
	return g.ID
}

func mintInviteViaAPI(t *testing.T, router http.Handler, token string, groupID uuid.UUID) string {
	t.Helper()
	rec := execRequest(t, router, "POST", "/api/v1/groups/"+groupID.String()+"/members", map[string]any{}, token)
	requireStatus(t, rec, http.StatusCreated)
	var inv models.GroupInvite
	parseJSONResponse(t, rec, &inv)
	return inv.Code
}

func joinViaAPI(t *testing.T, router http.Handler, token, code string) *httptest.ResponseRecorder {
	t.Helper()
	return execRequest(t, router, "POST", "/api/v1/groups/join", map[string]any{"code": code}, token)
}

// A removed member cannot walk back in with any code that existed when they
// were removed, their own included; a code minted afterwards re-invites them.
func TestGroupLifecycle_RemovedMemberCannotRejoinWithOldCode(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	admin := createTestUser(t, "lc-admin1@example.com", "Password123!")
	ex := createTestUser(t, "lc-ex1@example.com", "Password123!")
	adminTok, exTok := generateTestToken(admin.ID), generateTestToken(ex.ID)

	gid := createGroupViaAPI(t, router, adminTok, "Flat 3B")
	adminCode := mintInviteViaAPI(t, router, adminTok, gid)
	requireStatus(t, joinViaAPI(t, router, exTok, adminCode), http.StatusOK)
	spare := mintInviteViaAPI(t, router, exTok, gid)

	requireStatus(t, execRequest(t, router, "DELETE", "/api/v1/groups/"+gid.String()+"/members/"+ex.ID.String(), nil, adminTok), http.StatusNoContent)

	for _, c := range []struct{ name, code string }{{"their own code", spare}, {"the admin's code", adminCode}} {
		rec := joinViaAPI(t, router, exTok, c.code)
		require.Equal(t, http.StatusBadRequest, rec.Code, "rejoin with %s: %s", c.name, rec.Body.String())
	}
	requireStatus(t, execRequest(t, router, "GET", "/api/v1/groups/"+gid.String(), nil, exTok), http.StatusForbidden)

	fresh := mintInviteViaAPI(t, router, adminTok, gid)
	requireStatus(t, joinViaAPI(t, router, exTok, fresh), http.StatusOK)
	requireStatus(t, execRequest(t, router, "GET", "/api/v1/groups/"+gid.String(), nil, exTok), http.StatusOK)
}
