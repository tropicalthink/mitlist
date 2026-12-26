package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func (w choreTurnsWorld) as(user *models.User) choreTurnsWorld {
	w.tok = generateTestToken(user.ID)
	return w
}

func (w choreTurnsWorld) send(t *testing.T, method, path string, body any, want int) {
	t.Helper()
	router, _ := newChoreRouter(t)
	requireStatus(t, execRequest(t, router, method, "/api/v1/chores/"+path, body, w.tok), want)
}

// plan is the household's chores by name, as an app that asks for include
// reads them.
func (w choreTurnsWorld) plan(t *testing.T, include string) map[string]models.CurrentChore {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/current?group_id="+w.group.ID.String()+"&include="+include, nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var all []models.CurrentChore
	parseJSONResponse(t, rec, &all)
	chores := map[string]models.CurrentChore{}
	for _, c := range all {
		chores[c.Chore.Name] = c
	}
	return chores
}

func (w choreTurnsWorld) holder(t *testing.T, chore models.Chore) uuid.UUID {
	t.Helper()
	pending := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, pending)
	return pending.UserID
}

// Whoever does somebody else's turn has done their own next one: it goes to
// the person they covered for. Undone, everything is as it was.
func TestChoreTurn_CoveringForSomeoneIsNotATurnOnTop(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "daily", "assignment_type": "round-robin"})
	names := map[uuid.UUID]*models.User{w.alice.ID: w.alice, w.bob.ID: w.bob, w.carol.ID: w.carol}
	first := w.holder(t, chore)
	order := []uuid.UUID{first}
	w.as(names[first]).post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	order = append(order, w.holder(t, chore))
	third := *w.details(t, chore.ID).NextAssigneeUserID

	w.as(names[third]).post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	assert.Equal(t, order[1], w.holder(t, chore), "whoever was covered for is up next")
	assert.Equal(t, first, *w.details(t, chore.ID).NextAssigneeUserID)

	w.as(names[third]).post(t, "/api/v1/chores/"+chore.ID.String()+"/undo")
	assert.Equal(t, order[1], w.holder(t, chore))
	assert.Equal(t, third, *w.details(t, chore.ID).NextAssigneeUserID)
}

// "Bob did it", said by Alice: it counts for Bob.
func TestChoreTurn_DoneBySomebodyElse(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin"})
	w.send(t, http.MethodPost, chore.ID.String()+"/complete?done_by="+w.bob.ID.String(), map[string]any{}, http.StatusNoContent)
	load := w.load(t)
	require.Len(t, load, 1)
	assert.Equal(t, w.bob.ID, load[0].UserID)

	stranger := createTestUser(t, "stranger-turns@example.com", "Password123!")
	w.send(t, http.MethodPost, chore.ID.String()+"/complete?done_by="+stranger.ID.String(), map[string]any{}, http.StatusForbidden)
	w.send(t, http.MethodPost, chore.ID.String()+"/complete?done_by=bob", map[string]any{}, http.StatusBadRequest)
}

// A turn given to someone says so to an app that knows, and the giver takes
// theirs instead.
func TestChoreTurn_GivenAndTaken(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Kitchen", "frequency": "weekly", "assignment_type": "round-robin"})
	mine := w.holder(t, chore)
	w.tok = generateTestToken(mine)
	next := *w.details(t, chore.ID).NextAssigneeUserID

	w.send(t, http.MethodPatch, chore.ID.String()+"/pending", map[string]any{"assignee_id": next}, http.StatusNoContent)
	turn := w.plan(t, "handoffs,plan")["Kitchen"]
	require.NotNil(t, turn.PendingAssignment.HandedReason)
	assert.Equal(t, models.HandedGiven, *turn.PendingAssignment.HandedReason)
	assert.Equal(t, mine, *turn.PendingAssignment.HandedFrom)
	assert.Equal(t, next, turn.PendingAssignment.UserID)
	assert.Equal(t, mine, *turn.NextAssigneeUserID, "it was a swap: the giver is up next")
	assert.Nil(t, w.plan(t, "handoffs")["Kitchen"].PendingAssignment.HandedReason, "an app that knows only time away read a reason it does not know")

	w.send(t, http.MethodPatch, chore.ID.String()+"/pending", map[string]any{"assignee_id": mine}, http.StatusNoContent)
	turn = w.plan(t, "handoffs,plan")["Kitchen"]
	assert.Equal(t, models.HandedTaken, *turn.PendingAssignment.HandedReason)
	assert.Equal(t, next, *turn.NextAssigneeUserID)
}

// A one-off is over when it is done, and there again when that is undone.
func TestChore_AOneOffDoesNotComeBack(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Put up the shelf", "frequency": "none", "assignment_type": "round-robin"})
	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	assert.NotContains(t, w.plan(t, "handoffs"), "Put up the shelf")
	done := w.plan(t, "plan")["Put up the shelf"]
	assert.Nil(t, done.PendingAssignment)
	require.Len(t, done.Marks, 1)
	assert.Equal(t, w.alice.ID, done.Marks[0].By)

	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/undo")
	assert.NotNil(t, w.plan(t, "")["Put up the shelf"].PendingAssignment)
}

// A chore put away is nobody's turn and only the whole plan shows it; taken
// up again it is due today, not on the day it was left.
func TestChore_PutAwayAndBack(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Dust", "frequency": "weekly", "assignment_type": "round-robin"})
	_, err := testDB.Exec(context.Background(), `UPDATE chore_assignments SET due_date = NOW() - INTERVAL '30 days' WHERE chore_id = $1`, chore.ID)
	require.NoError(t, err)

	w.send(t, http.MethodPost, chore.ID.String()+"/offer", map[string]any{"kind": "put_away", "yes": true}, http.StatusNoContent)
	assert.NotContains(t, w.plan(t, "handoffs"), "Dust")
	away := w.plan(t, "plan")["Dust"]
	assert.False(t, away.Chore.IsActive)
	assert.Nil(t, away.PendingAssignment)

	w.send(t, http.MethodPatch, chore.ID.String(), map[string]any{"is_active": true}, http.StatusOK)
	back := w.plan(t, "")["Dust"].PendingAssignment
	require.NotNil(t, back)
	assert.WithinDuration(t, time.Now(), *back.DueDate, time.Minute)
}

// A chore moved to another day is due on that day, not once more on the old
// one.
func TestChore_AChangedPlanMovesTheOpenTurn(t *testing.T) {
	w := newChoreTurnsWorld(t)
	tomorrow, later := time.Now().UTC().AddDate(0, 0, 1), time.Now().UTC().AddDate(0, 0, 3)
	day := func(at time.Time) []string {
		return []string{map[string]string{"Sunday": "sunday", "Monday": "monday", "Tuesday": "tuesday", "Wednesday": "wednesday", "Thursday": "thursday", "Friday": "friday", "Saturday": "saturday"}[at.Weekday().String()]}
	}
	chore := w.createChore(t, map[string]any{"name": "Sheets", "frequency": "weekly", "period_config": day(tomorrow), "assignment_type": "round-robin"})
	w.send(t, http.MethodPatch, chore.ID.String(), map[string]any{"period_config": day(later)}, http.StatusOK)
	assert.Equal(t, later.Weekday(), w.details(t, chore.ID).PendingAssignment.DueDate.UTC().Weekday())
}

// What a household does teaches the plan: one offer, kept when waved away.
func TestChore_AnOfferIsMadeOnceAndAnswered(t *testing.T) {
	w := newChoreTurnsWorld(t)
	ctx := context.Background()
	chore := w.createChore(t, map[string]any{"name": "Mop", "frequency": "weekly", "assignment_type": "round-robin"})
	daily := w.createChore(t, map[string]any{"name": "Dishes", "frequency": "daily", "assignment_type": "round-robin"})
	done := func(id uuid.UUID, daysAgo ...int) {
		for _, d := range daysAgo {
			_, err := testDB.Exec(ctx, `
				WITH a AS (INSERT INTO chore_assignments (chore_id, user_id, status, assigned_at, completed_at)
					VALUES ($1, $2, 'completed', NOW() - make_interval(days => $3), NOW() - make_interval(days => $3)) RETURNING id)
				INSERT INTO chore_completions (assignment_id, group_id, completed_by, completed_at)
				SELECT id, $4, $2, NOW() - make_interval(days => $3) FROM a`, id, w.bob.ID, d, w.group.ID)
			require.NoError(t, err)
		}
	}
	done(chore.ID, 50, 40, 30, 20, 10)
	done(daily.ID, 3, 2, 1)
	_, err := testDB.Exec(ctx, `UPDATE chores SET updated_at = NOW() - INTERVAL '60 days' WHERE id = $1`, chore.ID)
	require.NoError(t, err)

	assert.Nil(t, w.plan(t, "handoffs")["Mop"].Offer)
	offer := w.plan(t, "plan")["Mop"].Offer
	require.NotNil(t, offer)
	assert.Equal(t, "rhythm", offer.Kind)
	assert.Equal(t, 10, offer.EveryDays)

	w.send(t, http.MethodPost, chore.ID.String()+"/offer", map[string]any{"kind": "sing", "yes": true}, http.StatusBadRequest)
	w.send(t, http.MethodPost, chore.ID.String()+"/offer", map[string]any{"kind": "rhythm", "yes": false}, http.StatusNoContent)
	_, err = testDB.Exec(ctx, `UPDATE chores SET offer_answered_at = NOW() - INTERVAL '60 days' WHERE id = $1`, chore.ID)
	require.NoError(t, err)
	assert.Nil(t, w.as(w.bob).plan(t, "plan")["Mop"].Offer, "offered again after a no")

	w.send(t, http.MethodPost, chore.ID.String()+"/offer", map[string]any{"kind": "rhythm", "every_days": 10, "yes": true}, http.StatusNoContent)
	changed := w.details(t, chore.ID).Chore
	assert.Equal(t, "daily", changed.Frequency)
	assert.Equal(t, 10, changed.PeriodInterval)
}

// The chores an app works from carry their supplies: without them the editor
// showed none, and saving anything else about the chore took them away.
func TestChore_SuppliesComeWithTheCurrentChores(t *testing.T) {
	w := newChoreTurnsWorld(t)
	w.createChore(t, map[string]any{"name": "Dishes", "frequency": "daily", "assignment_type": "round-robin", "supplies": []string{"Dish soap"}})
	assert.Equal(t, []string{"Dish soap"}, w.plan(t, "handoffs")["Dishes"].Chore.Supplies)
}

// A turn put off on a phone without a connection reaches the server after the
// day it was put off to: it is due since then, not refused.
func TestChoreTurn_PutOffToADayGoneBy(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin"})
	yesterday := time.Now().UTC().AddDate(0, 0, -1).Truncate(time.Second)
	w.send(t, http.MethodPatch, chore.ID.String()+"/pending", map[string]any{"due_date": yesterday}, http.StatusNoContent)
	assert.WithinDuration(t, yesterday, *w.details(t, chore.ID).PendingAssignment.DueDate, time.Second)
}
