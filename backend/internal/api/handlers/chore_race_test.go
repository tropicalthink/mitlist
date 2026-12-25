package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// The next turn is worked out from what was read a trip earlier. When the
// person it goes to has moved out meanwhile, a housemate gets it.
func TestChoreTurn_NextHolderMovedOutMeanwhile(t *testing.T) {
	w := newChoreTurnsWorld(t)
	ctx := context.Background()
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	repo := newTestChoreRepo()
	turn := w.details(t, chore.ID).PendingAssignment
	state, err := repo.GetRotationState(ctx, chore.ID)
	require.NoError(t, err)
	gone := state.MemberOrder[state.CurrentIndex]
	_, err = testDB.Exec(ctx, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, w.group.ID, gone)
	require.NoError(t, err)

	next := &models.ChoreAssignment{ChoreID: chore.ID, UserID: gone, Status: "pending", AssignedAt: time.Now()}
	done, err := repo.CompleteAssignmentAndAdvance(ctx, turn.ID, "completed", time.Now(), nil,
		&models.ChoreCompletion{AssignmentID: turn.ID, CompletedBy: w.alice.ID, CompletedAt: time.Now()}, state, next, nil)
	require.NoError(t, err)
	require.True(t, done)

	open, err := repo.GetPendingAssignmentByChore(ctx, chore.ID)
	require.NoError(t, err)
	assert.Equal(t, next.ID, open.ID)
	assert.NotEqual(t, gone, open.UserID, "the turn stayed with someone who has moved out")
	state, err = repo.GetRotationState(ctx, chore.ID)
	require.NoError(t, err)
	assert.NotContains(t, state.MemberOrder, gone)
}

// An undo that meets the next turn being done at the same moment changes
// nothing: neither that turn nor the one it would have opened again.
func TestChoreTurn_UndoMeetsTheNextTurnDone(t *testing.T) {
	w := newChoreTurnsWorld(t)
	ctx := context.Background()
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	path := "/api/v1/chores/" + chore.ID.String() + "/complete"
	repo := newTestChoreRepo()
	w.post(t, path)
	turns, err := repo.ListAssignments(ctx, chore.ID, 10, 0)
	require.NoError(t, err)
	require.Len(t, turns, 2)
	finished, successor := turns[0], turns[1]
	if finished.Status == "pending" {
		finished, successor = successor, finished
	}
	state, err := repo.GetRotationState(ctx, chore.ID)
	require.NoError(t, err)

	w.post(t, path)

	finished.Status, finished.CompletedAt = "pending", nil
	require.ErrorIs(t, repo.UndoTurn(ctx, &finished, &successor, state), repositories.ErrTurnMovedOn)
	turns, err = repo.ListAssignments(ctx, chore.ID, 10, 0)
	require.NoError(t, err)
	require.Len(t, turns, 3)
	done := 0
	for _, turn := range turns {
		if turn.Status == "completed" {
			done++
		}
	}
	assert.Equal(t, 2, done)
	assert.Equal(t, 2, w.details(t, chore.ID).Stats.TrackedCount)
}

// Time away, the turns it passes on and the news of it are one: when a turn
// cannot be passed, none of them happened.
func TestSetMemberAway_AllOrNothing(t *testing.T) {
	w := newChoreTurnsWorld(t)
	ctx := context.Background()
	w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	w.createChore(t, map[string]any{"name": "Floors", "frequency": "daily", "assignment_type": "round-robin", "assignment_config": []any{w.alice.ID, w.bob.ID}})
	today := time.Now().UTC()
	news := models.HouseholdChange{GroupID: w.group.ID, Kind: models.HouseholdChangeMemberAway, ActorID: w.alice.ID}
	var held []repositories.HeldTurn
	_, err := newTestChoreRepo().SetMemberAway(ctx, w.group.ID, w.alice.ID,
		choreschedule.DateRange{Start: today, End: today.AddDate(0, 0, 3)}, news,
		func(h []repositories.HeldTurn, _ *choreschedule.Household) ([]repositories.PassedTurn, error) {
			held = h
			return []repositories.PassedTurn{
				{Turn: h[0].Turn.ID, Chore: h[0].Chore.ID, To: w.bob.ID},
				{Turn: h[0].Turn.ID, Chore: h[0].Chore.ID, To: w.group.ID}, // nobody
			}, nil
		})
	require.Error(t, err)
	require.NotEmpty(t, held)

	for query, id := range map[string]any{
		`SELECT count(*) FROM member_away WHERE user_id = $1`:                              w.alice.ID,
		`SELECT count(*) FROM household_changes WHERE group_id = $1`:                       w.group.ID,
		`SELECT count(*) FROM chore_assignments WHERE id = $1 AND handed_from IS NOT NULL`: held[0].Turn.ID,
	} {
		var n int
		require.NoError(t, testDB.QueryRow(ctx, query, id).Scan(&n))
		assert.Zero(t, n, query)
	}
}
