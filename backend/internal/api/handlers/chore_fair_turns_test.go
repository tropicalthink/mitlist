package handlers

import (
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func (w choreTurnsWorld) postAs(t *testing.T, user *models.User, path string) {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodPost, path, map[string]any{}, generateTestToken(user.ID))
	require.Less(t, rec.Code, 300, "POST %s: %s", path, rec.Body.String())
}

func (w choreTurnsWorld) current(t *testing.T) []models.CurrentChore {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/current?group_id="+w.group.ID.String(), nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var current []models.CurrentChore
	parseJSONResponse(t, rec, &current)
	return current
}

func (w choreTurnsWorld) member(id uuid.UUID) *models.User {
	for _, u := range []*models.User{w.alice, w.bob, w.carol} {
		if u.ID == id {
			return u
		}
	}
	return nil
}

// A household setting up its chores in one go shares the first turns out:
// each new chore starts with whoever has the fewest open turns, not always
// with the first member.
func TestChore_NewChoresShareOutTheFirstTurns(t *testing.T) {
	w := newChoreTurnsWorld(t)
	for _, name := range []string{"Bins", "Dishes", "Vacuum", "Bathroom", "Laundry", "Mop"} {
		w.createChore(t, map[string]any{"name": name, "frequency": "weekly", "assignment_type": "round-robin"})
	}

	turns := map[uuid.UUID]int{}
	for _, c := range w.current(t) {
		require.NotNil(t, c.PendingAssignment, c.Chore.Name)
		turns[c.PendingAssignment.UserID]++
	}
	assert.Equal(t, 2, turns[w.alice.ID], "Alice's first turns")
	assert.Equal(t, 2, turns[w.bob.ID], "Bob's first turns")
	assert.Equal(t, 2, turns[w.carol.ID], "Carol's first turns")
}

// A turn someone else does for the person whose turn it was is credited to
// whoever did it: the household sees who really did it, and "whoever has
// done it least" still owes the person who was covered for.
func TestChore_ACoveredTurnIsCreditedToWhoDidIt(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "weekly", "assignment_type": "who-least-did-first"})
	path := "/api/v1/chores/" + chore.ID.String()

	owner := w.details(t, chore.ID).PendingAssignment.UserID
	helper := w.bob
	if owner == w.bob.ID {
		helper = w.carol
	}
	// The third housemate has done a chore of the same size elsewhere, so
	// the owner is the only one who has done nothing.
	for _, u := range []*models.User{w.alice, w.bob, w.carol} {
		if u.ID != owner && u.ID != helper.ID {
			other := w.createChore(t, map[string]any{"name": "Dishes", "frequency": "daily", "assignment_type": "round-robin"})
			w.postAs(t, u, "/api/v1/chores/"+other.ID.String()+"/complete")
			w.pause(t, other.ID)
		}
	}
	w.postAs(t, helper, path+"/complete")

	var last *models.ChoreAssignment
	for _, c := range w.current(t) {
		if c.Chore.ID == chore.ID {
			last = c.LastAssignment
		}
	}
	require.NotNil(t, last)
	assert.Equal(t, owner, last.UserID, "the turn was still the owner's")
	require.NotNil(t, last.CompletedBy, "the listing does not say who did it")
	assert.Equal(t, helper.ID, *last.CompletedBy)

	details := w.details(t, chore.ID)
	require.NotNil(t, details.LastAssignment)
	require.NotNil(t, details.LastAssignment.CompletedBy)
	assert.Equal(t, helper.ID, *details.LastAssignment.CompletedBy)

	// Nobody but the helper has done it, so the owner is still the one who
	// has done it least.
	require.NotNil(t, details.PendingAssignment)
	assert.Equal(t, owner, details.PendingAssignment.UserID,
		"the next turn went to %v; the covered owner has still done none", w.member(details.PendingAssignment.UserID).Email)
}
