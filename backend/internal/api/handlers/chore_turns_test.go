package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// choreTurnsWorld is one household of three: Alice, Bob and Carol.
type choreTurnsWorld struct {
	alice, bob, carol *models.User
	group             *models.Group
	tok               string
}

func newChoreTurnsWorld(t *testing.T) choreTurnsWorld {
	t.Helper()
	clearTables(t)
	w := choreTurnsWorld{
		alice: createTestUser(t, "alice-turns@example.com", "Password123!"),
		bob:   createTestUser(t, "bob-turns@example.com", "Password123!"),
		carol: createTestUser(t, "carol-turns@example.com", "Password123!"),
	}
	w.group = &models.Group{Name: "Turns", Currency: "EUR", CreatedBy: w.alice.ID}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), w.group))
	addTestMembership(t, w.group.ID, w.alice.ID, "admin")
	addTestMembership(t, w.group.ID, w.bob.ID, "member")
	addTestMembership(t, w.group.ID, w.carol.ID, "member")
	w.tok = generateTestToken(w.alice.ID)
	return w
}

func (w choreTurnsWorld) createChore(t *testing.T, body map[string]any) models.Chore {
	t.Helper()
	router, _ := newChoreRouter(t)
	body["group_id"] = w.group.ID
	rec := execRequest(t, router, http.MethodPost, "/api/v1/chores", body, w.tok)
	requireStatus(t, rec, http.StatusCreated)
	var chore models.Chore
	parseJSONResponse(t, rec, &chore)
	return chore
}

func (w choreTurnsWorld) post(t *testing.T, path string) {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodPost, path, map[string]any{}, w.tok)
	require.Less(t, rec.Code, 300, "POST %s: %s", path, rec.Body.String())
}

func (w choreTurnsWorld) details(t *testing.T, choreID uuid.UUID) models.ChoreDetails {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/"+choreID.String()+"/details", nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var details models.ChoreDetails
	parseJSONResponse(t, rec, &details)
	return details
}

func (w choreTurnsWorld) load(t *testing.T) []models.ChoreLoadEntry {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/load?group_id="+w.group.ID.String()+"&days=7", nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var load []models.ChoreLoadEntry
	parseJSONResponse(t, rec, &load)
	return load
}

// An undone completion did not happen: it no longer counts toward the
// chore's history or anyone's share of the work, and doing the chore again
// counts once.
func TestChore_UndoneCompletionNoLongerCounts(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin"})
	path := "/api/v1/chores/" + chore.ID.String()

	w.post(t, path+"/complete")
	require.Equal(t, 1, w.details(t, chore.ID).Stats.TrackedCount)

	w.post(t, path+"/undo")
	assert.Equal(t, 0, w.details(t, chore.ID).Stats.TrackedCount, "the undone completion still counts in the chore's history")
	assert.Empty(t, w.load(t), "the undone completion still counts in the household's load")

	w.post(t, path+"/complete")
	assert.Equal(t, 1, w.details(t, chore.ID).Stats.TrackedCount)
}

// A chore nobody is assigned to has no turn to give back: undoing its last
// completion removes it rather than leaving the chore assigned to whoever
// completed it.
func TestChore_UndoOnAnUnassignedChoreLeavesItUnassigned(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Water plants", "frequency": "weekly", "assignment_type": "no-assignment"})
	path := "/api/v1/chores/" + chore.ID.String()

	w.post(t, path+"/complete")
	w.post(t, path+"/undo")

	details := w.details(t, chore.ID)
	assert.Nil(t, details.PendingAssignment, "undo left the unassigned chore assigned to the person who had done it")
	assert.Equal(t, 0, details.Stats.TrackedCount)
}

// Choosing who does a chore after it was created takes effect on the next
// turns: a member left out never gets a turn again.
func TestChore_EditingWhoDoesAChoreChangesTheRotation(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Dishes", "frequency": "daily", "assignment_type": "round-robin"})
	path := "/api/v1/chores/" + chore.ID.String()

	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodPatch, path, map[string]any{"assignment_config": []uuid.UUID{w.alice.ID, w.bob.ID}}, w.tok)
	requireStatus(t, rec, http.StatusOK)

	// The turn already handed out stays with whoever holds it; every turn
	// after it goes to Alice or Bob.
	for turn := 0; turn < 4; turn++ {
		w.post(t, path+"/complete")
		pending := w.details(t, chore.ID).PendingAssignment
		require.NotNil(t, pending)
		assert.NotEqual(t, w.carol.ID, pending.UserID, "turn %d went to Carol, who was taken off the chore", turn+1)
	}
}

// A chore made for anyone and then given to the household in turns starts
// its turns: Done on it is recorded instead of answering "no turn".
func TestChore_GivingAnUnassignedChoreTurnsStartsThem(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Descale the kettle", "frequency": "none", "assignment_type": "no-assignment"})
	path := "/api/v1/chores/" + chore.ID.String()

	router, _ := newChoreRouter(t)
	requireStatus(t, execRequest(t, router, http.MethodPatch, path, map[string]any{"assignment_type": "round-robin"}, w.tok), http.StatusOK)
	require.NotNil(t, w.details(t, chore.ID).PendingAssignment, "nobody's turn after giving the chore turns")

	w.post(t, path+"/complete")
	assert.Equal(t, 1, w.details(t, chore.ID).Stats.TrackedCount)
}

// Taken off turns, a chore is nobody's turn: the turn handed out before
// does not stay with its holder.
func TestChore_TakingAChoreOffTurnsLeavesItUnassigned(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Dishes", "frequency": "daily", "assignment_type": "round-robin"})
	path := "/api/v1/chores/" + chore.ID.String()
	require.NotNil(t, w.details(t, chore.ID).PendingAssignment)

	router, _ := newChoreRouter(t)
	requireStatus(t, execRequest(t, router, http.MethodPatch, path, map[string]any{"assignment_type": "no-assignment"}, w.tok), http.StatusOK)
	assert.Nil(t, w.details(t, chore.ID).PendingAssignment, "the chore is still someone's turn")

	w.post(t, path+"/complete")
	details := w.details(t, chore.ID)
	assert.Equal(t, 1, details.Stats.TrackedCount)
	assert.Nil(t, details.PendingAssignment)
}
