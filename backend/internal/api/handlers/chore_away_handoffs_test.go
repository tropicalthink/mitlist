package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func (w choreTurnsWorld) currentAs(t *testing.T, user *models.User, query string) []models.CurrentChore {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/current?group_id="+w.group.ID.String()+query, nil, generateTestToken(user.ID))
	requireStatus(t, rec, http.StatusOK)
	var current []models.CurrentChore
	parseJSONResponse(t, rec, &current)
	return current
}

func (w choreTurnsWorld) awayAs(t *testing.T, user *models.User, query string) []models.MemberAway {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/away?group_id="+w.group.ID.String()+query, nil, generateTestToken(user.ID))
	requireStatus(t, rec, http.StatusOK)
	var away []models.MemberAway
	parseJSONResponse(t, rec, &away)
	return away
}

// A turn passed on because its holder is away says who it came from, why
// and till when (plans/072 thread 6), only to a reader that asks; back
// early, the time away no longer covers it.
func TestAwayHandoffs_TheTurnSaysWhoItCameFrom(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	before := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, before)
	owner := w.member(before.UserID)
	require.Equal(t, http.StatusOK, w.setAway(t, owner, awayDay(0), awayDay(3)).StatusCode)

	heir := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, heir)
	require.NotEqual(t, owner.ID, heir.UserID)

	turn := w.currentAs(t, w.member(heir.UserID), "&include=handoffs")[0].PendingAssignment
	require.NotNil(t, turn)
	require.Equal(t, &owner.ID, turn.HandedFrom)
	require.NotNil(t, turn.HandedReason)
	assert.Equal(t, models.HandedAway, *turn.HandedReason)
	require.NotNil(t, turn.AwayEndsOn)
	assert.Equal(t, awayDay(3), *turn.AwayEndsOn)

	plain := w.currentAs(t, w.member(heir.UserID), "")[0].PendingAssignment
	assert.Nil(t, plain.HandedFrom, "a reader that does not ask gets no handoff")
	assert.Nil(t, plain.HandedReason)
	assert.Nil(t, plain.AwayEndsOn)

	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodDelete, "/api/v1/chores/away?group_id="+w.group.ID.String(), nil, generateTestToken(owner.ID))
	require.Less(t, rec.Code, 300, rec.Body.String())
	back := w.currentAs(t, w.member(heir.UserID), "&include=handoffs")[0].PendingAssignment
	assert.Equal(t, &owner.ID, back.HandedFrom, "the turn still came from them")
	assert.Nil(t, back.AwayEndsOn, "back early: no time away covers the turn")
}

// A turn that changes hands another way forgets where it came from.
func TestAwayHandoffs_AnotherHandoverForgetsIt(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	owner := w.member(w.details(t, chore.ID).PendingAssignment.UserID)
	require.Equal(t, http.StatusOK, w.setAway(t, owner, awayDay(0), awayDay(3)).StatusCode)
	heir := w.details(t, chore.ID).PendingAssignment
	_, err := testDB.Exec(context.Background(), `UPDATE chore_assignments SET handed_reason = 'away' WHERE id = $1`, heir.ID)
	require.NoError(t, err)

	repo := newTestChoreRepo()
	other := w.alice
	if other.ID == heir.UserID || other.ID == owner.ID {
		other = w.bob
	}
	if other.ID == heir.UserID || other.ID == owner.ID {
		other = w.carol
	}
	moved := *heir
	moved.UserID = other.ID
	require.NoError(t, repo.UpdateAssignment(context.Background(), &moved, nil))
	turn := w.currentAs(t, other, "&include=handoffs")[0].PendingAssignment
	assert.Nil(t, turn.HandedFrom)
	assert.Nil(t, turn.HandedReason)
}

// Back from time away that passed turns on, the reader's own ended time away
// comes with how many (include=ended), for "Your turns are yours again.";
// a housemate does not get it, and time away that passed nothing on is not
// sent.
func TestAwayHandoffs_BackFromTimeAway(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	owner := w.member(w.details(t, chore.ID).PendingAssignment.UserID)
	require.Equal(t, http.StatusOK, w.setAway(t, owner, awayDay(0), awayDay(3)).StatusCode)
	assert.Len(t, w.awayAs(t, owner, "&include=ended"), 1, "time away not over yet is listed once")

	// The time away is over: it was last week, the turn was due in it.
	ctx := context.Background()
	_, err := testDB.Exec(ctx, `UPDATE member_away SET starts_on = $2, ends_on = $3 WHERE user_id = $1`, owner.ID, awayDay(-6), awayDay(-2))
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, `UPDATE chore_assignments SET due_date = NOW() - INTERVAL '4 days' WHERE handed_from = $1`, owner.ID)
	require.NoError(t, err)

	assert.Empty(t, w.awayAs(t, owner, ""), "a reader that does not ask gets no ended time away")
	ended := w.awayAs(t, owner, "&include=ended")
	require.Len(t, ended, 1)
	assert.Equal(t, owner.ID, ended[0].UserID)
	assert.Equal(t, awayDay(-2), ended[0].EndsOn)
	assert.Equal(t, 1, ended[0].Handed)

	housemate := w.alice
	if housemate.ID == owner.ID {
		housemate = w.bob
	}
	assert.Empty(t, w.awayAs(t, housemate, "&include=ended"), "only the reader's own")

	w.awayInThePast(t, housemate, -6, -2)
	assert.Empty(t, w.awayAs(t, housemate, "&include=ended"), "time away that passed nothing on")
}
