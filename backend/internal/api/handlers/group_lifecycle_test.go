package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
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

// Housemates' open apps hear that a deleted account and a retired guest left
// the household, as they do when someone leaves it themselves.
func TestGroupLifecycle_DeletionAndRetirementPublishMemberLeft(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	gone := createTestUser(t, "lc-gone@example.com", "Password123!")
	guest := createTestUser(t, "lc-guest3@example.com", "Password123!")
	mem := createTestUser(t, "lc-mem3@example.com", "Password123!")
	goneTok, guestTok, memTok := generateTestToken(gone.ID), generateTestToken(guest.ID), generateTestToken(mem.ID)
	gid := createGroupViaAPI(t, router, memTok, "House")
	code := mintInviteViaAPI(t, router, memTok, gid)
	requireStatus(t, joinViaAPI(t, router, goneTok, code), http.StatusOK)
	requireStatus(t, joinViaAPI(t, router, guestTok, code), http.StatusOK)

	hub := sse.New()
	var mu sync.Mutex
	var left []string
	hub.OnPublish(func(e sse.Event) {
		if e.Type != "member:left" || e.GroupID != gid.String() {
			return
		}
		var payload map[string]string
		_ = json.Unmarshal(e.Payload, &payload)
		mu.Lock()
		left = append(left, payload["user_id"])
		mu.Unlock()
	})

	users := services.NewUserService(newTestUserRepo(), nil, nil, nil, nil)
	users.SetHub(hub)
	require.NoError(t, users.DeleteMe(context.Background(), gone.ID))

	_, err := testDB.Exec(context.Background(), `
		UPDATE users SET is_guest = TRUE, is_active = FALSE, guest_locked_at = now() - interval '181 days'
		WHERE id = $1`, guest.ID)
	require.NoError(t, err)
	cleanup := jobs.NewGuestCleanup(testDB, logger.New("test"))
	cleanup.SetHub(hub)
	cleanup.Run()

	mu.Lock()
	defer mu.Unlock()
	require.Equal(t, []string{gone.ID.String(), guest.ID.String()}, left)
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

// choreTurnHeldBy files a weekly chore in the household and hands its
// current turn to holder, due in two hours.
func choreTurnHeldBy(t *testing.T, choreRouter http.Handler, token string, groupID, holder uuid.UUID) (uuid.UUID, time.Time) {
	t.Helper()
	rec := execRequest(t, choreRouter, "POST", "/api/v1/chores", map[string]any{
		"group_id": groupID.String(), "name": "Take out the bins", "rotation_type": "round_robin", "frequency": "weekly", "is_active": true,
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var chore models.Chore
	parseJSONResponse(t, rec, &chore)
	due := time.Now().UTC().Add(2 * time.Hour).Truncate(time.Second)
	rec = execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+chore.ID.String()+"/pending", map[string]any{
		"due_date": due, "assignee_id": holder,
	}, token)
	requireStatus(t, rec, http.StatusNoContent)
	return chore.ID, due
}

// pendingTurn is the chore's current turn as the household's chore list shows it.
func pendingTurn(t *testing.T, choreRouter http.Handler, token string, groupID, choreID uuid.UUID) *models.ChoreAssignment {
	t.Helper()
	rec := execRequest(t, choreRouter, "GET", "/api/v1/chores/current?group_id="+groupID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var current []models.CurrentChore
	parseJSONResponse(t, rec, &current)
	for _, c := range current {
		if c.Chore.ID == choreID {
			return c.PendingAssignment
		}
	}
	t.Fatalf("chore %s not in the household's current chores", choreID)
	return nil
}

func householdNotifications(t *testing.T, userID, groupID uuid.UUID) int {
	t.Helper()
	var n int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT count(*) FROM notifications WHERE user_id = $1 AND group_id = $2`, userID, groupID).Scan(&n))
	return n
}

// A removed member's chore turn passes to the next person in the rotation,
// due when it was due, and the reminder for it reaches that person, not the
// one who is gone.
func TestGroupLifecycle_RemovedMembersChoreTurnPassesOn(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "lc-admin3@example.com", "Password123!")
	ex := createTestUser(t, "lc-ex3@example.com", "Password123!")
	adminTok, exTok := generateTestToken(admin.ID), generateTestToken(ex.ID)

	gid := createGroupViaAPI(t, router, adminTok, "Chore House")
	requireStatus(t, joinViaAPI(t, router, exTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, due := choreTurnHeldBy(t, choreRouter, adminTok, gid, ex.ID)
	householdAtNine(t, gid)

	requireStatus(t, execRequest(t, router, "DELETE", "/api/v1/groups/"+gid.String()+"/members/"+ex.ID.String(), nil, adminTok), http.StatusNoContent)

	who := map[uuid.UUID]string{admin.ID: "admin", ex.ID: "removed member"}
	turn := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, turn, "the chore still has a turn")
	require.Equal(t, "admin", who[turn.UserID], "the turn passes to the next person in the rotation")
	require.NotNil(t, turn.DueDate)
	require.True(t, due.Equal(*turn.DueDate), "the turn keeps its due date: want %s, got %s", due, turn.DueDate)

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	// The reminder goes out on the morning of the turn's day (the household's
	// zone is UTC here).
	morning := time.Date(due.Year(), due.Month(), due.Day(), 9, 30, 0, 0, time.UTC)
	jobs.NewChoreReminderWithDispatcher(testDB, notif, logger.New("test")).RunAt(morning)
	require.Zero(t, householdNotifications(t, ex.ID, gid), "nothing about the household reaches someone who left it")
	require.Equal(t, 1, householdNotifications(t, admin.ID, gid), "the reminder reaches whoever holds the turn now")
}

// A deleted account's chore turn passes on too, and the rotation goes on
// without it.
func TestGroupLifecycle_DeletedAccountsChoreTurnPassesOn(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	authRouter, _ := newAuthRouter(t)
	admin := createTestUser(t, "lc-admin3d@example.com", "Password123!")
	gone := createTestUser(t, "lc-gone3d@example.com", "Password123!")
	adminTok, goneTok := generateTestToken(admin.ID), generateTestToken(gone.ID)

	gid := createGroupViaAPI(t, router, adminTok, "Chore House")
	requireStatus(t, joinViaAPI(t, router, goneTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, gone.ID)

	requireStatus(t, execRequest(t, authRouter, "DELETE", "/api/v1/auth/me", nil, goneTok), http.StatusNoContent)

	who := map[uuid.UUID]string{admin.ID: "admin", gone.ID: "deleted account"}
	turn := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, turn, "the chore still has a turn")
	require.Equal(t, "admin", who[turn.UserID], "the turn passes to the next person in the rotation")

	requireStatus(t, execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/complete", map[string]any{}, adminTok), http.StatusNoContent)
	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.Equal(t, "admin", who[next.UserID], "the next turn skips the deleted account")
}

// Turns that already sat with former members (people removed, or accounts
// deleted, before the fix) pass on when the migration runs.
func TestGroupLifecycle_MigrationPassesOnFormerMembersTurns(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "lc-admin3m@example.com", "Password123!")
	ex := createTestUser(t, "lc-ex3m@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)

	gid := createGroupViaAPI(t, router, adminTok, "Old House")
	requireStatus(t, joinViaAPI(t, router, generateTestToken(ex.ID), mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, ex.ID)
	// What removal used to leave: the membership ended, the turn and the
	// place in the rotation still the removed member's.
	_, err := testDB.Exec(context.Background(), `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, gid, ex.ID)
	require.NoError(t, err)

	up, err := os.ReadFile("../../../migrations/000085_settle_former_members.up.sql")
	require.NoError(t, err)
	_, err = testDB.Exec(context.Background(), string(up))
	require.NoError(t, err)

	who := map[uuid.UUID]string{admin.ID: "admin", ex.ID: "removed member"}
	turn := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, turn)
	require.Equal(t, "admin", who[turn.UserID])
	requireStatus(t, execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/complete", map[string]any{}, adminTok), http.StatusNoContent)
	require.Equal(t, "admin", who[pendingTurn(t, choreRouter, adminTok, gid, choreID).UserID], "the rotation goes on without them")
}

// The household's last admin can leave a household that has other members:
// the longest-standing of them runs it from then on. Leaving is not a
// removal, so the invite codes the household has out keep working. A sole
// member still cannot leave; deleting the household is how they go.
func TestGroupLifecycle_LastAdminLeavesAndHandsOver(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	admin := createTestUser(t, "lc-admin4@example.com", "Password123!")
	first := createTestUser(t, "lc-first4@example.com", "Password123!")
	later := createTestUser(t, "lc-later4@example.com", "Password123!")
	newcomer := createTestUser(t, "lc-new4@example.com", "Password123!")
	adminTok, firstTok := generateTestToken(admin.ID), generateTestToken(first.ID)

	gid := createGroupViaAPI(t, router, adminTok, "Flat 4")
	code := mintInviteViaAPI(t, router, adminTok, gid)
	requireStatus(t, joinViaAPI(t, router, firstTok, code), http.StatusOK)
	requireStatus(t, joinViaAPI(t, router, generateTestToken(later.ID), code), http.StatusOK)

	rec := execRequest(t, router, "DELETE", "/api/v1/groups/"+gid.String()+"/members/"+admin.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusNoContent)

	requireStatus(t, execRequest(t, router, "GET", "/api/v1/groups/"+gid.String(), nil, adminTok), http.StatusForbidden)
	names := map[uuid.UUID]string{admin.ID: "admin who left", first.ID: "first", later.ID: "later", newcomer.ID: "newcomer"}
	require.Equal(t, map[string]string{"first": "admin", "later": "member"}, activeRoles(t, router, firstTok, gid, names))
	requireStatus(t, joinViaAPI(t, router, generateTestToken(newcomer.ID), code), http.StatusOK)

	solo := createGroupViaAPI(t, router, firstTok, "Just me")
	rec = execRequest(t, router, "DELETE", "/api/v1/groups/"+solo.String()+"/members/"+first.ID.String(), nil, firstTok)
	requireStatus(t, rec, http.StatusBadRequest)
}
