package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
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

// activeRoles is the household's roster as a member sees it: who is in it
// (by the names given, the user id for anyone else) and with which role.
func activeRoles(t *testing.T, router http.Handler, token string, groupID uuid.UUID, names map[uuid.UUID]string) map[string]string {
	t.Helper()
	rec := execRequest(t, router, "GET", "/api/v1/groups/"+groupID.String()+"/members", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var roster []models.GroupMemberProfile
	parseJSONResponse(t, rec, &roster)
	roles := map[string]string{}
	for _, p := range roster {
		name, ok := names[p.UserID]
		if !ok {
			name = p.UserID.String()
		}
		roles[name] = p.Role
	}
	return roles
}

// A household whose only admin deletes their account keeps working: the
// account leaves the roster and the longest-standing remaining member runs
// the household.
func TestGroupLifecycle_DeletedSoleAdminHandsOverToLongestMember(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	authRouter, _ := newAuthRouter(t)
	admin := createTestUser(t, "lc-admin2@example.com", "Password123!")
	first := createTestUser(t, "lc-first2@example.com", "Password123!")
	later := createTestUser(t, "lc-later2@example.com", "Password123!")
	adminTok, firstTok, laterTok := generateTestToken(admin.ID), generateTestToken(first.ID), generateTestToken(later.ID)

	gid := createGroupViaAPI(t, router, adminTok, "House")
	code := mintInviteViaAPI(t, router, adminTok, gid)
	requireStatus(t, joinViaAPI(t, router, firstTok, code), http.StatusOK)
	requireStatus(t, joinViaAPI(t, router, laterTok, code), http.StatusOK)

	requireStatus(t, execRequest(t, authRouter, "DELETE", "/api/v1/auth/me", nil, adminTok), http.StatusNoContent)

	names := map[uuid.UUID]string{admin.ID: "deleted admin", first.ID: "first", later.ID: "later"}
	require.Equal(t, map[string]string{"first": "admin", "later": "member"}, activeRoles(t, router, laterTok, gid, names))
	rename := execRequest(t, router, "PATCH", "/api/v1/groups/"+gid.String(), map[string]any{"name": "Renamed"}, firstTok)
	requireStatus(t, rename, http.StatusOK)
}

// A guest retired by the cleanup job leaves its households the same way.
func TestGroupLifecycle_RetiredGuestAdminHandsOver(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	guest := createTestUser(t, "lc-guest2@example.com", "Password123!")
	mem := createTestUser(t, "lc-mem2@example.com", "Password123!")
	guestTok, memTok := generateTestToken(guest.ID), generateTestToken(mem.ID)

	gid := createGroupViaAPI(t, router, guestTok, "Guest House")
	requireStatus(t, joinViaAPI(t, router, memTok, mintInviteViaAPI(t, router, guestTok, gid)), http.StatusOK)
	_, err := testDB.Exec(context.Background(), `
		UPDATE users SET is_guest = TRUE, is_active = FALSE, guest_locked_at = now() - interval '181 days'
		WHERE id = $1`, guest.ID)
	require.NoError(t, err)

	jobs.NewGuestCleanup(testDB, logger.New("test")).Run()

	names := map[uuid.UUID]string{guest.ID: "retired guest", mem.ID: "member"}
	require.Equal(t, map[string]string{"member": "admin"}, activeRoles(t, router, memTok, gid, names))
}

// Accounts deleted before the fix left active memberships behind. The
// migration ends them and hands each household left without an admin to its
// longest-standing remaining member.
func TestGroupLifecycle_MigrationEndsGhostMemberships(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	ghost := createTestUser(t, "lc-ghost2@example.com", "Password123!")
	first := createTestUser(t, "lc-first2m@example.com", "Password123!")
	later := createTestUser(t, "lc-later2m@example.com", "Password123!")
	ghostTok, firstTok := generateTestToken(ghost.ID), generateTestToken(first.ID)

	gid := createGroupViaAPI(t, router, ghostTok, "Haunted")
	code := mintInviteViaAPI(t, router, ghostTok, gid)
	requireStatus(t, joinViaAPI(t, router, firstTok, code), http.StatusOK)
	requireStatus(t, joinViaAPI(t, router, generateTestToken(later.ID), code), http.StatusOK)
	// What account deletion used to leave: a tombstoned user, still an
	// active admin.
	_, err := testDB.Exec(context.Background(), `UPDATE users SET deleted_at = now(), is_active = FALSE WHERE id = $1`, ghost.ID)
	require.NoError(t, err)

	up, err := os.ReadFile("../../../migrations/000085_settle_former_members.up.sql")
	require.NoError(t, err)
	_, err = testDB.Exec(context.Background(), string(up))
	require.NoError(t, err)

	names := map[uuid.UUID]string{ghost.ID: "ghost", first.ID: "first", later.ID: "later"}
	require.Equal(t, map[string]string{"first": "admin", "later": "member"}, activeRoles(t, router, firstTok, gid, names))
}
