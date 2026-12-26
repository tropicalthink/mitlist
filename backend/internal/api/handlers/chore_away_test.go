package handlers

import (
	"context"
	"net/http"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

func awayDay(offset int) string {
	return time.Now().UTC().AddDate(0, 0, offset).Format("2006-01-02")
}

func (w choreTurnsWorld) setAway(t *testing.T, user *models.User, from, to string) *http.Response {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodPut, "/api/v1/chores/away",
		map[string]any{"group_id": w.group.ID, "starts_on": from, "ends_on": to}, generateTestToken(user.ID))
	return rec.Result()
}

func (w choreTurnsWorld) away(t *testing.T) []models.MemberAway {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/away?group_id="+w.group.ID.String(), nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var away []models.MemberAway
	parseJSONResponse(t, rec, &away)
	return away
}

// pause sets chores aside, so their open turns do not count in a test about
// work done.
func (w choreTurnsWorld) pause(t *testing.T, ids ...uuid.UUID) {
	t.Helper()
	_, err := testDB.Exec(context.Background(), `UPDATE chores SET is_active = FALSE WHERE id = ANY($1)`, ids)
	require.NoError(t, err)
}

// awayInThePast records a holiday that is over, as the app could not.
func (w choreTurnsWorld) awayInThePast(t *testing.T, user *models.User, from, to int) {
	t.Helper()
	_, err := testDB.Exec(context.Background(),
		`INSERT INTO member_away (group_id, user_id, starts_on, ends_on) VALUES ($1, $2, $3, $4)`,
		w.group.ID, user.ID, awayDay(from), awayDay(to))
	require.NoError(t, err)
}

// A turn that falls in someone's holiday goes to a housemate, due the same
// day, and the rotation passes over them until they are back.
func TestChoreAway_TurnsInTheHolidayPassOn(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	before := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, before)
	owner := w.member(before.UserID)

	res := w.setAway(t, owner, awayDay(0), awayDay(14))
	require.Equal(t, http.StatusOK, res.StatusCode)

	after := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, after)
	assert.NotEqual(t, owner.ID, after.UserID, "the turn stayed with %s, who is away", owner.Email)
	require.NotNil(t, after.DueDate)
	assert.True(t, before.DueDate.Equal(*after.DueDate), "passing the turn on moved its day")

	for turn := 0; turn < 4; turn++ {
		w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
		next := w.details(t, chore.ID).PendingAssignment
		require.NotNil(t, next)
		assert.NotEqual(t, owner.ID, next.UserID, "turn %d went to %s, who is away", turn+1, owner.Email)
	}

	listed := w.away(t)
	require.Len(t, listed, 1)
	assert.Equal(t, owner.ID, listed[0].UserID)
	assert.Equal(t, awayDay(0), listed[0].StartsOn)
	assert.Equal(t, awayDay(14), listed[0].EndsOn)
}

// "Next up" names who the turn will really pass to: never someone away on
// that turn's day, nobody at all when it would come back to the same person.
func TestChoreAway_NextUpIsWhoTakesTheTurn(t *testing.T) {
	w := newChoreTurnsWorld(t)
	router, _ := newChoreRouter(t)
	for _, frequency := range []string{"daily", "weekly"} {
		chore := w.createChore(t, map[string]any{"name": frequency, "frequency": frequency, "assignment_type": "round-robin"})
		first := w.details(t, chore.ID)
		require.NotNil(t, first.NextAssigneeUserID)
		away := w.member(*first.NextAssigneeUserID)
		turn := first.PendingAssignment.DueDate.UTC()
		due := turn.AddDate(0, 0, map[string]int{"daily": 1, "weekly": 7}[frequency]).Format(time.DateOnly)

		// Home again before the turn's day: still next.
		require.Equal(t, http.StatusOK, w.setAway(t, away, awayDay(0), turn.AddDate(0, 0, -1).Format(time.DateOnly)).StatusCode)
		assert.Equal(t, away.ID, *w.details(t, chore.ID).NextAssigneeUserID, frequency)

		require.Equal(t, http.StatusOK, w.setAway(t, away, due, due).StatusCode)
		said := w.details(t, chore.ID).NextAssigneeUserID
		require.NotNil(t, said, frequency)
		assert.NotEqual(t, away.ID, *said, frequency)
		rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/current?group_id="+w.group.ID.String(), nil, w.tok)
		requireStatus(t, rec, http.StatusOK)
		var current []models.CurrentChore
		parseJSONResponse(t, rec, &current)
		for _, c := range current {
			if c.Chore.ID == chore.ID {
				require.NotNil(t, c.NextAssigneeUserID, frequency)
				assert.Equal(t, *said, *c.NextAssigneeUserID, frequency)
			}
		}
		// Done by whoever's turn it is: a housemate covering would swap.
		w.as(w.member(w.holder(t, chore))).post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
		assert.Equal(t, *said, w.details(t, chore.ID).PendingAssignment.UserID, frequency)
		_, err := testDB.Exec(context.Background(), "DELETE FROM member_away")
		require.NoError(t, err)
	}

	// A temporary member whose last day comes before the turn.
	chore := w.createChore(t, map[string]any{"name": "Leaving", "frequency": "weekly", "assignment_type": "round-robin"})
	leaving := *w.details(t, chore.ID).NextAssigneeUserID
	_, err := testDB.Exec(context.Background(), "UPDATE group_memberships SET leaves_on = $2 WHERE user_id = $1", leaving, awayDay(3))
	require.NoError(t, err)
	said := w.details(t, chore.ID).NextAssigneeUserID
	require.NotNil(t, said)
	assert.NotEqual(t, leaving, *said)

	// Everyone else away: it stays with whoever has it, so no name.
	pending := w.details(t, chore.ID).PendingAssignment.UserID
	for _, m := range []*models.User{w.alice, w.bob, w.carol} {
		if m.ID != pending {
			w.awayInThePast(t, m, 0, 60)
		}
	}
	assert.Nil(t, w.details(t, chore.ID).NextAssigneeUserID)
}

// Being back early ends the holiday: the rotation reaches them again.
func TestChoreAway_BackEarly(t *testing.T) {
	w := newChoreTurnsWorld(t)
	require.Equal(t, http.StatusOK, w.setAway(t, w.bob, awayDay(1), awayDay(10)).StatusCode)
	require.Len(t, w.away(t), 1)

	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodDelete, "/api/v1/chores/away?group_id="+w.group.ID.String(), nil, generateTestToken(w.bob.ID))
	require.Less(t, rec.Code, 300, rec.Body.String())
	assert.Empty(t, w.away(t))
}

// A holiday is the member's own: a range that ends before it starts, or is
// already over, is refused, and only members can say they are away.
func TestChoreAway_Refusals(t *testing.T) {
	w := newChoreTurnsWorld(t)
	assert.Equal(t, http.StatusBadRequest, w.setAway(t, w.bob, awayDay(5), awayDay(2)).StatusCode)
	assert.Equal(t, http.StatusBadRequest, w.setAway(t, w.bob, awayDay(-5), awayDay(-1)).StatusCode)

	stranger := createTestUser(t, "stranger-away@example.com", "Password123!")
	assert.Equal(t, http.StatusForbidden, w.setAway(t, stranger, awayDay(0), awayDay(3)).StatusCode)
}

// "Whoever has done least" counts effort points, not turns.
func TestChore_LeastDoneCountsEffort(t *testing.T) {
	w := newChoreTurnsWorld(t)
	bathroom := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "weekly", "assignment_type": "round-robin", "effort": 3})
	bins := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin", "effort": 1})
	vacuum := w.createChore(t, map[string]any{"name": "Vacuum", "frequency": "weekly", "assignment_type": "who-least-did-first", "effort": 2})

	w.postAs(t, w.alice, "/api/v1/chores/"+bathroom.ID.String()+"/complete") // Alice 3
	w.postAs(t, w.bob, "/api/v1/chores/"+bins.ID.String()+"/complete")       // Bob 1
	// Their next turns, open now, would count too: set them aside.
	w.pause(t, bathroom.ID, bins.ID)
	w.postAs(t, w.carol, "/api/v1/chores/"+vacuum.ID.String()+"/complete") // Carol 2

	next := w.details(t, vacuum.ID).PendingAssignment
	require.NotNil(t, next)
	assert.Equal(t, w.bob.ID, next.UserID, "the next turn went to %s; Bob has done the least work", w.member(next.UserID).Email)
}

// Back from a holiday, a member owes nothing for the days away: the work
// done meanwhile was Bob's and Carol's share, so "whoever has done least"
// does not hand Alice every turn.
func TestChore_LeastDoneOwesNothingForTimeAway(t *testing.T) {
	w := newChoreTurnsWorld(t)
	w.awayInThePast(t, w.alice, -20, -1)
	bathroom := w.createChore(t, map[string]any{"name": "Bathroom", "frequency": "weekly", "assignment_type": "round-robin", "effort": 3})
	kitchen := w.createChore(t, map[string]any{"name": "Kitchen", "frequency": "weekly", "assignment_type": "round-robin", "effort": 3})
	for range 2 {
		w.postAs(t, w.bob, "/api/v1/chores/"+bathroom.ID.String()+"/complete")
		w.postAs(t, w.carol, "/api/v1/chores/"+kitchen.ID.String()+"/complete")
	}
	// Bob and Carol did 6 points each while Alice was away.
	_, err := testDB.Exec(context.Background(), `UPDATE chore_completions SET completed_at = NOW() - INTERVAL '10 days'`)
	require.NoError(t, err)
	_, err = testDB.Exec(context.Background(), `UPDATE group_memberships SET joined_at = NOW() - INTERVAL '60 days'`)
	require.NoError(t, err)
	w.pause(t, bathroom.ID, kitchen.ID)

	bins := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin", "effort": 1})
	vacuum := w.createChore(t, map[string]any{"name": "Vacuum", "frequency": "weekly", "assignment_type": "who-least-did-first", "effort": 2})
	w.postAs(t, w.alice, "/api/v1/chores/"+bins.ID.String()+"/complete") // today: Alice 1
	w.pause(t, bins.ID)
	w.postAs(t, w.bob, "/api/v1/chores/"+vacuum.ID.String()+"/complete") // today: Bob 2

	// Counting turns alone, Alice (1 point to Bob's 8 and Carol's 6) would
	// be next. Against what each owed, Carol is furthest behind.
	next := w.details(t, vacuum.ID).PendingAssignment
	require.NotNil(t, next)
	assert.Equal(t, w.carol.ID, next.UserID, "the next turn went to %s", w.member(next.UserID).Email)
}

// A chore's effort is kept, and the household's split counts it.
func TestChore_EffortIsKeptAndCountedInTheSplit(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Oven", "frequency": "monthly", "assignment_type": "round-robin", "effort": 3})
	require.NotNil(t, chore.Effort)
	assert.Equal(t, 3, *chore.Effort)

	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodPatch, "/api/v1/chores/"+chore.ID.String(), map[string]any{"name": "Clean the oven"}, w.tok)
	requireStatus(t, rec, http.StatusOK)
	got := w.details(t, chore.ID).Chore
	require.NotNil(t, got.Effort, "an edit that did not mention effort dropped it")
	assert.Equal(t, 3, *got.Effort)

	rec = execRequest(t, router, http.MethodPost, "/api/v1/chores",
		map[string]any{"group_id": w.group.ID, "name": "Too big", "effort": 5}, w.tok)
	assert.Equal(t, http.StatusBadRequest, rec.Code)

	w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
	load := w.load(t)
	require.Len(t, load, 1)
	assert.Equal(t, 1, load[0].CompletedCount)
	assert.Equal(t, 3, load[0].Points)
}

type recordingDispatcher struct {
	mu    sync.Mutex
	users []uuid.UUID
	group bool
}

func (d *recordingDispatcher) DispatchToGroup(_ context.Context, _, _ uuid.UUID, _, _, _ string, _ models.NotificationPayload) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.group = true
	return nil
}

func (d *recordingDispatcher) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, _, _, _ string, _ models.NotificationPayload) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.users = append(d.users, users...)
	return nil
}

// Someone away hears nothing about chores: no reminders, no weekly summary.
func TestChoreAway_NotificationsStayQuiet(t *testing.T) {
	w := newChoreTurnsWorld(t)
	ctx := context.Background()
	first := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin"})
	second := w.createChore(t, map[string]any{"name": "Dishes", "frequency": "weekly", "assignment_type": "round-robin"})
	awayOwner := w.member(w.details(t, first.ID).PendingAssignment.UserID)
	homeOwner := w.member(w.details(t, second.ID).PendingAssignment.UserID)
	require.NotEqual(t, awayOwner.ID, homeOwner.ID)
	// Both jobs run on the household's Monday morning (its zone is UTC): the
	// chores are due later that day, and the holiday runs from yesterday
	// past that Monday.
	morning := digestMorning()
	_, err := testDB.Exec(ctx, `UPDATE groups SET time_zone = 'UTC' WHERE id = $1`, w.group.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, `UPDATE chore_assignments SET due_date = $1 WHERE status = 'pending'`, morning.Add(2*time.Hour))
	require.NoError(t, err)
	w.awayInThePast(t, awayOwner, -1, 8)

	reminders := &recordingDispatcher{}
	jobs.NewChoreReminderWithDispatcher(testDB, reminders, logger.New("test")).RunAt(morning)
	assert.Contains(t, reminders.users, homeOwner.ID)
	assert.NotContains(t, reminders.users, awayOwner.ID, "someone away was reminded of a chore")

	w.post(t, "/api/v1/chores/"+second.ID.String()+"/complete")
	summary := &recordingDispatcher{}
	jobs.NewWeeklySummaryWithDispatcher(testDB, summary, logger.New("test")).RunAt(morning)
	assert.False(t, summary.group, "the weekly summary went to the whole household")
	assert.Contains(t, summary.users, homeOwner.ID)
	assert.NotContains(t, summary.users, awayOwner.ID, "someone away got the weekly summary")
}
