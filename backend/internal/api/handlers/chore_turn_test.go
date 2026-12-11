package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A home screen widget's "done" names the turn it showed. Replayed late
// (queued offline while a housemate completed it and the turn moved on), it
// must not complete the next person's turn.
func TestAChoreCompletionThatNamesAnOldTurnCompletesNothing(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "turn-admin@example.com", "Password123!")
	sam := createTestUser(t, "turn-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Turn House")
	requireStatus(t, joinViaAPI(t, router, samTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	url := "/api/v1/chores/" + choreID.String() + "/complete"

	shown := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, shown)
	tap := map[string]any{"assignment_id": shown.ID.String()}
	requireStatus(t, execRequest(t, choreRouter, "POST", url, tap, adminTok), http.StatusNoContent)
	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotEqual(t, shown.ID, next.ID)

	rec := execRequest(t, choreRouter, "POST", url, tap, adminTok)
	requireStatus(t, rec, http.StatusConflict)
	still := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, still)
	require.Equal(t, next.ID, still.ID, "the next person's turn is still theirs to do")
}

// The app names the turn in the query (a server that predates the field
// ignores a query parameter, where it refuses an unknown body field).
func TestAChoreCompletionNamingAnOldTurnInTheQueryCompletesNothing(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "qturn-admin@example.com", "Password123!")
	sam := createTestUser(t, "qturn-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Query Turn House")
	requireStatus(t, joinViaAPI(t, router, samTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	url := "/api/v1/chores/" + choreID.String() + "/complete?assignment_id="

	shown := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, shown)
	requireStatus(t, execRequest(t, choreRouter, "POST", url+shown.ID.String(), map[string]any{}, adminTok), http.StatusNoContent)
	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotEqual(t, shown.ID, next.ID)

	requireStatus(t, execRequest(t, choreRouter, "POST", url+shown.ID.String(), map[string]any{}, adminTok), http.StatusConflict)
	still := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, still)
	require.Equal(t, next.ID, still.ID, "the next person's turn is still theirs to do")
}

// A skip queued offline names the turn it skipped. Replayed after the turn
// moved on, it must not skip the next person's turn.
func TestAChoreSkipThatNamesAnOldTurnSkipsNothing(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "skip-admin@example.com", "Password123!")
	sam := createTestUser(t, "skip-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Skip House")
	requireStatus(t, joinViaAPI(t, router, samTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	base := "/api/v1/chores/" + choreID.String()

	shown := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, shown)
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/complete", map[string]any{}, adminTok), http.StatusNoContent)
	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotEqual(t, shown.ID, next.ID)

	rec := execRequest(t, choreRouter, "POST", base+"/skip?assignment_id="+shown.ID.String(), map[string]any{}, adminTok)
	requireStatus(t, rec, http.StatusConflict)
	still := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, still)
	require.Equal(t, next.ID, still.ID, "the next person's turn is still theirs")

	// The turn it names, current, is skipped as before.
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/skip?assignment_id="+next.ID.String(), map[string]any{}, adminTok), http.StatusNoContent)
}

// A tap queued offline and sent later says when the turn was done: the
// next turn counts from then, as it would have had the phone been online,
// not from when the request arrived.
func TestAChoreDoneOfflineCountsFromWhenItWasDone(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "late-admin@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Late House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	// A chore that has been around for a while (a new one starts today),
	// whose turn was due four days ago.
	_, err := testDB.Exec(context.Background(), `UPDATE chores SET start_date = now() - interval '30 days' WHERE id = $1`, choreID)
	require.NoError(t, err)
	_, err = testDB.Exec(context.Background(), `UPDATE chore_assignments SET due_date = now() - interval '4 days' WHERE chore_id = $1 AND status = 'pending'`, choreID)
	require.NoError(t, err)

	doneAt := time.Now().UTC().Add(-3 * 24 * time.Hour).Truncate(time.Second)
	// A query parameter: a server that predates it ignores it, where an
	// unknown body field is refused.
	rec := execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/complete?completed_at="+doneAt.Format(time.RFC3339),
		map[string]any{}, adminTok)
	requireStatus(t, rec, http.StatusNoContent)

	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotNil(t, next.DueDate)
	// Weekly: a week after it was done, four days from now.
	require.WithinDuration(t, doneAt.Add(7*24*time.Hour), *next.DueDate, 2*time.Hour)
}

// Done early (the bins put out the night before a Monday turn), the next
// turn counts from the turn's own day, not from the tap: it must not come
// back on the day just done.
func TestAChoreDoneEarlyDoesNotComeBackTheSameDay(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "early-admin@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Early House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	due := time.Now().UTC().Add(2 * 24 * time.Hour).Truncate(time.Second)
	requireStatus(t, execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+choreID.String()+"/pending",
		map[string]any{"due_date": due, "assignee_id": admin.ID}, adminTok), http.StatusNoContent)

	requireStatus(t, execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/complete",
		map[string]any{}, adminTok), http.StatusNoContent)

	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotNil(t, next.DueDate)
	// Weekly: a week after the turn's day.
	require.WithinDuration(t, due.Add(7*24*time.Hour), *next.DueDate, 2*time.Hour)
}

// An unassigned chore done offline is dated when it was done too.
func TestAnUnassignedChoreDoneOfflineIsDatedWhenItWasDone(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "open-admin@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Open House")
	rec := execRequest(t, choreRouter, "POST", "/api/v1/chores", map[string]any{
		"group_id": gid.String(), "name": "Water the plants", "rotation_type": "round_robin",
		"assignment_type": "no-assignment", "frequency": "weekly", "is_active": true,
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var chore models.Chore
	parseJSONResponse(t, rec, &chore)

	doneAt := time.Now().UTC().Add(-3 * 24 * time.Hour).Truncate(time.Second)
	requireStatus(t, execRequest(t, choreRouter, "POST", "/api/v1/chores/"+chore.ID.String()+"/complete?completed_at="+doneAt.Format(time.RFC3339),
		map[string]any{}, adminTok), http.StatusNoContent)

	var got time.Time
	require.NoError(t, testDB.QueryRow(context.Background(), `
		SELECT cc.completed_at FROM chore_completions cc
		JOIN chore_assignments ca ON ca.id = cc.assignment_id
		WHERE ca.chore_id = $1 ORDER BY cc.completed_at DESC LIMIT 1`, chore.ID).Scan(&got))
	require.WithinDuration(t, doneAt, got, time.Second)
}

// Skipped early (away this week, the night before a Monday turn), the
// occasion is skipped: the next turn is the following one, not the same
// Monday again.
func TestAChoreSkippedEarlyDoesNotComeBackTheSameDay(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "skipearly-admin@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Skip Early House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	due := time.Now().UTC().Add(2 * 24 * time.Hour).Truncate(time.Second)
	requireStatus(t, execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+choreID.String()+"/pending",
		map[string]any{"due_date": due, "assignee_id": admin.ID}, adminTok), http.StatusNoContent)

	requireStatus(t, execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/skip",
		map[string]any{}, adminTok), http.StatusNoContent)

	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotNil(t, next.DueDate)
	require.WithinDuration(t, due.Add(7*24*time.Hour), *next.DueDate, 2*time.Hour)
}

// An undo names the turn it takes back. Sent after a housemate finished
// the next turn, it must not take theirs back.
func TestAnUndoNamingAnOlderTurnUndoesNothing(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "undo-admin@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Undo House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	base := "/api/v1/chores/" + choreID.String()

	first := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/complete", map[string]any{}, adminTok), http.StatusNoContent)
	second := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/complete", map[string]any{}, adminTok), http.StatusNoContent)
	third := pendingTurn(t, choreRouter, adminTok, gid, choreID)

	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/undo?assignment_id="+first.ID.String(), nil, adminTok), http.StatusConflict)
	still := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.Equal(t, third.ID, still.ID, "the latest turn stays as it is")

	// Naming the latest finished turn undoes it as before.
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/undo?assignment_id="+second.ID.String(), nil, adminTok), http.StatusNoContent)
	back := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.Equal(t, second.ID, back.ID)
}

// A Done sent late is dated when it was done, so the turn it starts can be
// older than the one it finished. Undo still takes back the latest Done.
func TestAnUndoAfterADoneSentLateTakesBackTheLatestTurn(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "undolate-admin@example.com", "Password123!")
	adminTok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Undo Late House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	base := "/api/v1/chores/" + choreID.String()

	late := time.Now().UTC().Add(-time.Hour).Format(time.RFC3339)
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/complete?completed_at="+late, map[string]any{}, adminTok), http.StatusNoContent)
	second := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, second)
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/complete", map[string]any{}, adminTok), http.StatusNoContent)

	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/undo?assignment_id="+second.ID.String(), nil, adminTok), http.StatusNoContent)
	back := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, back)
	require.Equal(t, second.ID, back.ID)
}
