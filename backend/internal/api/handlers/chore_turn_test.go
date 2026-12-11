package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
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

	rec := execRequest(t, choreRouter, "POST", base+"/skip", map[string]any{"assignment_id": shown.ID.String()}, adminTok)
	requireStatus(t, rec, http.StatusConflict)
	still := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, still)
	require.Equal(t, next.ID, still.ID, "the next person's turn is still theirs")

	// The turn it names, current, is skipped as before.
	requireStatus(t, execRequest(t, choreRouter, "POST", base+"/skip", map[string]any{"assignment_id": next.ID.String()}, adminTok), http.StatusNoContent)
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
	// A chore that has been around for a while (a new one starts today).
	_, err := testDB.Exec(context.Background(), `UPDATE chores SET start_date = now() - interval '30 days' WHERE id = $1`, choreID)
	require.NoError(t, err)

	doneAt := time.Now().UTC().Add(-3 * 24 * time.Hour).Truncate(time.Second)
	rec := execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/complete",
		map[string]any{"completed_at": doneAt}, adminTok)
	requireStatus(t, rec, http.StatusNoContent)

	next := pendingTurn(t, choreRouter, adminTok, gid, choreID)
	require.NotNil(t, next)
	require.NotNil(t, next.DueDate)
	// Weekly: a week after it was done, four days from now.
	require.WithinDuration(t, doneAt.Add(7*24*time.Hour), *next.DueDate, 2*time.Hour)
}
