package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/url"
	"slices"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// cleaningWorld is a household of three with a cleaning plan (plans/076) whose
// week began two days ago: Kitchen (Counters, Stove), Bathroom and Floors.
type cleaningWorld struct {
	choreTurnsWorld
	id, kitchen, bathroom, floors, counters, stove uuid.UUID
}

type cleaningAnswer struct {
	Chores []models.CurrentChore `json:"chores"`
	Plan   *models.CleaningPlan  `json:"cleaning_plan"`
}

func (a cleaningAnswer) chore(t *testing.T, id uuid.UUID) models.CurrentChore {
	t.Helper()
	at := slices.IndexFunc(a.Chores, func(c models.CurrentChore) bool { return c.Chore.ID == id })
	require.GreaterOrEqual(t, at, 0, "the chore is not in the answer")
	return a.Chores[at]
}

func (a cleaningAnswer) area(t *testing.T, id uuid.UUID) models.CleaningArea {
	t.Helper()
	at := slices.IndexFunc(a.Plan.Areas, func(c models.CleaningArea) bool { return c.ID == id })
	require.GreaterOrEqual(t, at, 0, "the area is not in the plan")
	return a.Plan.Areas[at]
}

// who has the area this week.
func (a cleaningAnswer) who(t *testing.T, area uuid.UUID) uuid.UUID {
	t.Helper()
	turn := a.chore(t, area).PendingAssignment
	require.NotNil(t, turn, "nobody has the area")
	return turn.UserID
}

func newCleaningWorld(t *testing.T) cleaningWorld {
	t.Helper()
	w := cleaningWorld{
		choreTurnsWorld: newChoreTurnsWorld(t),
		id:              uuid.New(), kitchen: uuid.New(), bathroom: uuid.New(), floors: uuid.New(), counters: uuid.New(), stove: uuid.New(),
	}
	w.save(t, w.whole(), http.StatusNoContent)
	return w
}

func (w cleaningWorld) whole() map[string]any {
	return map[string]any{
		"every_weeks": 1, "share": false, "everyone": true,
		"people":  []uuid.UUID{w.alice.ID, w.bob.ID, w.carol.ID},
		"week_on": awayDay(-2), "swaps_on": awayDay(5),
		"areas": []map[string]any{
			{"id": w.kitchen, "name": "Kitchen", "position": 0, "parts": []map[string]any{
				{"id": w.counters, "title": "Counters", "position": 0}, {"id": w.stove, "title": "Stove", "position": 1},
			}},
			{"id": w.bathroom, "name": "Bathroom", "position": 1},
			{"id": w.floors, "name": "Floors", "position": 2},
		},
	}
}

func (w cleaningWorld) as(user *models.User) cleaningWorld {
	w.choreTurnsWorld = w.choreTurnsWorld.as(user)
	return w
}

func (w cleaningWorld) ask(t *testing.T, method, path string, body any, want int) {
	t.Helper()
	router, _ := newChoreRouter(t)
	requireStatus(t, execRequest(t, router, method, "/api/v1/cleaning-plans/"+w.id.String()+path, body, w.tok), want)
}

func (w cleaningWorld) save(t *testing.T, body map[string]any, want int) {
	t.Helper()
	body["group_id"] = w.group.ID
	w.ask(t, http.MethodPut, "", body, want)
}

func (w cleaningWorld) read(t *testing.T) cleaningAnswer {
	t.Helper()
	router, _ := newChoreRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/chores/current?include=handoffs,plan,cleaning&group_id="+w.group.ID.String(), nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var got cleaningAnswer
	parseJSONResponse(t, rec, &got)
	return got
}

func (w cleaningWorld) tick(t *testing.T, part uuid.UUID, turn uuid.UUID, want int) {
	t.Helper()
	router, _ := newChoreRouter(t)
	requireStatus(t, execRequest(t, router, http.MethodPatch,
		"/api/v1/chores/subtasks/"+part.String()+"?assignment_id="+turn.String()+"&ticked_at="+url.QueryEscape(time.Now().Add(-time.Minute).Format(time.RFC3339)),
		map[string]any{"completed": true}, w.tok), want)
}

// daysLater has days pass: everything the household has is that much older.
func (w cleaningWorld) daysLater(t *testing.T, days int) {
	t.Helper()
	ctx := context.Background()
	type turn struct {
		ID, Area uuid.UUID
		On       time.Time
	}
	rows, err := testDB.Query(ctx, `SELECT id, chore_id, week_on FROM chore_assignments WHERE week_on IS NOT NULL ORDER BY week_on`)
	require.NoError(t, err)
	turns, err := pgx.CollectRows(rows, pgx.RowToStructByPos[turn])
	require.NoError(t, err)
	require.NoError(t, pgx.BeginFunc(ctx, testDB, func(tx pgx.Tx) error {
		for _, sql := range []string{
			`SET LOCAL session_replication_role = replica`, // a turn's id says its week, so ids move too
			`UPDATE cleaning_plans SET week_on = week_on - $1::int, swaps_on = swaps_on - $1::int`,
			`UPDATE cleaning_swaps SET week_on = week_on - $1::int`,
			`UPDATE chores SET created_at = created_at - make_interval(days => $1::int)`,
			`UPDATE chore_assignments SET week_on = week_on - $1::int, due_date = due_date - make_interval(days => $1::int),
				assigned_at = assigned_at - make_interval(days => $1::int), completed_at = completed_at - make_interval(days => $1::int)`,
			`UPDATE chore_completions SET completed_at = completed_at - make_interval(days => $1::int)`,
			`UPDATE chore_subtasks SET created_at = created_at - make_interval(days => $1::int), ticked_at = ticked_at - make_interval(days => $1::int)`,
		} {
			args := []any{days}
			if sql[:3] == "SET" {
				args = nil
			}
			if _, err := tx.Exec(ctx, sql, args...); err != nil {
				return err
			}
		}
		for _, a := range turns {
			id := choreschedule.WeekTurn(a.Area, a.On.AddDate(0, 0, -days))
			for _, sql := range []string{
				`UPDATE chore_assignments SET id = $2 WHERE id = $1`,
				`UPDATE chore_completions SET assignment_id = $2 WHERE assignment_id = $1`,
			} {
				if _, err := tx.Exec(ctx, sql, a.ID, id); err != nil {
					return err
				}
			}
		}
		return nil
	}))
}

func turnDays(t *testing.T) (weeks, passed int) {
	t.Helper()
	weeks, passed, err := services.NewChoreService(newTestChoreRepo(), newTestGroupRepo(), newTestListRepo()).TurnDays(context.Background())
	require.NoError(t, err)
	return weeks, passed
}

func TestCleaning_StartsAndIsRead(t *testing.T) {
	w := newCleaningWorld(t)
	w.save(t, w.whole(), http.StatusNoContent) // its answer was lost: the same again

	got := w.read(t)
	require.NotNil(t, got.Plan)
	assert.Len(t, got.Chores, 3)
	assert.Equal(t, awayDay(-2), got.Plan.WeekOn)
	assert.Equal(t, awayDay(5), got.Plan.SwapsOn)
	assert.Equal(t, awayDay(5), got.Plan.SwapsAt.UTC().Format(time.DateOnly))
	assert.Equal(t, 1, got.Plan.NextNo)
	assert.True(t, got.Plan.Everyone)
	have := map[uuid.UUID]bool{}
	for _, area := range []uuid.UUID{w.kitchen, w.bathroom, w.floors} {
		c := got.chore(t, area)
		require.NotNil(t, c.PendingAssignment)
		assert.Equal(t, awayDay(-2), *c.PendingAssignment.WeekOn)
		assert.Equal(t, w.id, *c.Chore.PlanID)
		assert.Equal(t, awayDay(4), c.PendingAssignment.DueDate.UTC().Format(time.DateOnly), "an area is due on the last day of its week")
		require.NotNil(t, c.NextAssigneeUserID)
		assert.NotEqual(t, c.PendingAssignment.UserID, *c.NextAssigneeUserID)
		assert.Nil(t, c.Offer)
		have[c.PendingAssignment.UserID] = true
	}
	assert.Len(t, have, 3, "everyone has an area")

	// An app that knows no plan reads three weekly chores with somebody's name.
	old := w.plan(t, "handoffs")
	require.Contains(t, old, "Kitchen")
	assert.Equal(t, "weekly", old["Kitchen"].Chore.Frequency)
	assert.NotEqual(t, "overdue", old["Kitchen"].DueStatus)

	// There is one plan in a household.
	other := w
	other.id = uuid.New()
	body := w.whole()
	body["areas"] = []map[string]any{{"id": uuid.New(), "name": "Hall", "position": 0}}
	other.save(t, body, http.StatusConflict)
	assert.Empty(t, w.load(t), "an area is nobody's share of the chores")
}

// Two people can change places for one week, this one or a later one, and it
// can be taken back.
func TestCleaning_Swap(t *testing.T) {
	w := newCleaningWorld(t)
	before := w.read(t)
	a, b := before.who(t, w.kitchen), before.who(t, w.bathroom)
	swap := "/swaps/" + uuid.NewString()
	for range 2 { // and sent again
		w.ask(t, http.MethodPut, swap, map[string]any{"week_on": awayDay(-2), "a": a, "b": b}, http.StatusNoContent)
	}
	got := w.read(t)
	assert.Equal(t, b, got.who(t, w.kitchen))
	assert.Equal(t, a, got.who(t, w.bathroom))
	assert.Equal(t, before.who(t, w.floors), got.who(t, w.floors))
	require.Len(t, got.Plan.Swaps, 1)
	assert.Equal(t, before.chore(t, w.kitchen).NextAssigneeUserID, got.chore(t, w.kitchen).NextAssigneeUserID, "next week goes on as if nothing had happened")
	w.ask(t, http.MethodDelete, swap, nil, http.StatusNoContent)
	w.ask(t, http.MethodDelete, swap, nil, http.StatusNoContent)
	got = w.read(t)
	assert.Equal(t, a, got.who(t, w.kitchen))
	assert.Empty(t, got.Plan.Swaps)

	next := *got.chore(t, w.kitchen).NextAssigneeUserID
	other := *got.chore(t, w.floors).NextAssigneeUserID
	w.ask(t, http.MethodPut, "/swaps/"+uuid.NewString(), map[string]any{"week_on": awayDay(5), "a": next, "b": other}, http.StatusNoContent)
	assert.Equal(t, other, *w.read(t).chore(t, w.kitchen).NextAssigneeUserID)
	w.daysLater(t, 7)
	got = w.read(t)
	assert.Equal(t, other, got.who(t, w.kitchen), "the week they agreed on came")
	assert.Equal(t, next, got.who(t, w.floors))

	w.ask(t, http.MethodPut, "/swaps/"+uuid.NewString(), map[string]any{"week_on": awayDay(-9), "a": a, "b": b}, http.StatusConflict)
	w.ask(t, http.MethodPut, "/swaps/"+uuid.NewString(), map[string]any{"week_on": awayDay(6), "a": a, "b": b}, http.StatusConflict)

	// An app that knows no plan hands the area over as it does a chore.
	to := got.who(t, w.bathroom)
	from := got.who(t, w.kitchen)
	w.send(t, http.MethodPatch, w.kitchen.String()+"/pending", map[string]any{"assignee_id": to}, http.StatusNoContent)
	got = w.read(t)
	assert.Equal(t, to, got.who(t, w.kitchen))
	assert.Equal(t, from, got.who(t, w.bathroom))
}

// The week ends by itself, and what was left is the next person's to know
// about, not to do on top. Whoever reads first sees the new week.
func TestCleaning_ANewWeekStartsFresh(t *testing.T) {
	for _, byJob := range []bool{false, true} {
		w := newCleaningWorld(t)
		first := w.read(t)
		w.tick(t, w.counters, first.chore(t, w.kitchen).PendingAssignment.ID, http.StatusOK)
		w.post(t, "/api/v1/chores/"+w.bathroom.String()+"/complete")
		done := w.read(t).chore(t, w.bathroom)
		assert.Nil(t, done.PendingAssignment, "an area comes back with the next week, not before")
		require.NotNil(t, done.LastAssignment)
		w.daysLater(t, 7)
		if byJob {
			jobs.NewChoreDays(testDB, nil, logger.New("test")).Run()
			weeks, _ := turnDays(t)
			assert.Zero(t, weeks, "the next run has nothing left to do")
		}

		got := w.read(t)
		assert.Equal(t, awayDay(-2), got.Plan.WeekOn)
		assert.Equal(t, 2, got.Plan.NextNo)
		for _, area := range []uuid.UUID{w.kitchen, w.bathroom, w.floors} {
			assert.Equal(t, awayDay(-2), *got.chore(t, area).PendingAssignment.WeekOn)
			assert.Equal(t, *first.chore(t, area).NextAssigneeUserID, got.who(t, area))
		}
		kitchen := got.area(t, w.kitchen)
		assert.True(t, kitchen.Undone)
		assert.Equal(t, []uuid.UUID{w.stove}, kitchen.Left)
		assert.False(t, got.area(t, w.bathroom).Undone)
		for _, part := range got.chore(t, w.kitchen).Subtasks {
			assert.False(t, part.Completed, "%s is still ticked", part.Title)
		}
	}
}

// Several weeks nobody looked: the plan goes on from today, not from then.
func TestCleaning_ManyWeeksLater(t *testing.T) {
	w := newCleaningWorld(t)
	w.daysLater(t, 7*4+1)
	got := w.read(t)
	assert.Equal(t, awayDay(-3), got.Plan.WeekOn)
	assert.Equal(t, awayDay(4), got.Plan.SwapsOn)
	assert.Equal(t, 5, got.Plan.NextNo)
	var open, all int
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT count(*) FILTER (WHERE status = 'pending'), count(*) FROM chore_assignments`).Scan(&open, &all))
	assert.Equal(t, 3, open)
	assert.Equal(t, 6, all, "weeks nobody opened are not made up afterwards")
}

// What was ticked without a connection belongs to the week it was ticked in.
func TestCleaning_ASwapDayThatArrivesLate(t *testing.T) {
	w := newCleaningWorld(t)
	w.daysLater(t, 6)
	before := w.read(t)
	// Said on a phone that was offline while the week ended.
	w.save(t, map[string]any{"swaps_on": awayDay(-2)}, http.StatusNoContent)
	got := w.read(t)
	assert.Equal(t, awayDay(5), got.Plan.SwapsOn)
	assert.Equal(t, before.who(t, w.kitchen), got.who(t, w.kitchen), "the running week stays as it is")
}

func TestCleaning_TicksThatArriveLate(t *testing.T) {
	w := newCleaningWorld(t)
	first := w.read(t)
	kitchen, bathroom := first.chore(t, w.kitchen).PendingAssignment.ID, first.chore(t, w.bathroom).PendingAssignment
	doer := first.who(t, w.bathroom)
	w.daysLater(t, 7)
	kitchen = choreschedule.WeekTurn(w.kitchen, time.Now().UTC().AddDate(0, 0, -9).Truncate(24*time.Hour))
	late := choreschedule.WeekTurn(w.bathroom, time.Now().UTC().AddDate(0, 0, -9).Truncate(24*time.Hour))
	require.NotEqual(t, bathroom.ID, late)

	w.tick(t, w.counters, kitchen, http.StatusOK)
	got := w.read(t)
	assert.Equal(t, []uuid.UUID{w.stove}, got.area(t, w.kitchen).Left)
	for _, part := range got.chore(t, w.kitchen).Subtasks {
		assert.False(t, part.Completed, "last week's tick shows this week")
	}

	at := url.QueryEscape(time.Now().UTC().AddDate(0, 0, -4).Format(time.RFC3339))
	path := w.bathroom.String() + "/complete?assignment_id=" + late.String() + "&completed_at=" + at
	doing := w.as(w.member(doer))
	doing.send(t, http.MethodPost, path, map[string]any{}, http.StatusNoContent)
	doing.send(t, http.MethodPost, path, map[string]any{}, http.StatusConflict)
	got = w.read(t)
	assert.False(t, got.area(t, w.bathroom).Undone, "it was done last week after all")
	assert.NotNil(t, got.chore(t, w.bathroom).PendingAssignment, "this week's turn is still to do")
	require.NotEmpty(t, got.chore(t, w.bathroom).Marks)
	assert.Equal(t, doer, got.chore(t, w.bathroom).Marks[0].By)
	assert.LessOrEqual(t, got.chore(t, w.bathroom).Marks[0].On, awayDay(-3))
}

// Whoever is away most of a week, or leaves, has somebody else do their area.
func TestCleaning_PeopleComeAndGo(t *testing.T) {
	w := newCleaningWorld(t)
	first := w.read(t)
	gone := w.member(first.who(t, w.kitchen))
	require.Equal(t, http.StatusOK, w.setAway(t, gone, awayDay(0), awayDay(3)).StatusCode)
	got := w.read(t)
	assert.NotEqual(t, gone.ID, got.who(t, w.kitchen))
	require.NotNil(t, got.chore(t, w.kitchen).PendingAssignment.HandedFrom)
	assert.Equal(t, gone.ID, *got.chore(t, w.kitchen).PendingAssignment.HandedFrom)
	assert.Equal(t, models.HandedAway, *got.chore(t, w.kitchen).PendingAssignment.HandedReason)
	require.Len(t, got.Plan.Away, 1)

	// Somebody moves out with their area open.
	leaver := w.member(got.who(t, w.floors))
	if leaver.ID == w.alice.ID {
		leaver = w.member(got.who(t, w.bathroom))
	}
	groups, _ := newGroupRouter(t)
	requireStatus(t, execRequest(t, groups, http.MethodDelete, "/api/v1/groups/"+w.group.ID.String()+"/members/"+leaver.ID.String(), nil, generateTestToken(leaver.ID)), http.StatusNoContent)
	reader := w.as(w.alice)
	if leaver.ID == w.alice.ID {
		reader = w.as(w.bob)
	}
	got = reader.read(t)
	for _, area := range []uuid.UUID{w.kitchen, w.bathroom, w.floors} {
		assert.NotEqual(t, leaver.ID, got.who(t, area))
		assert.NotEqual(t, leaver.ID, *got.chore(t, area).NextAssigneeUserID)
	}
	assert.Len(t, got.Plan.People, 2)
	assert.NotContains(t, got.Plan.People, leaver.ID)

	// Somebody new is in it from the next swap on.
	dave := createTestUser(t, "dave-turns@example.com", "Password123!")
	addTestMembership(t, w.group.ID, dave.ID, "member")
	got = reader.read(t)
	assert.Contains(t, got.Plan.People, dave.ID)
	for _, area := range []uuid.UUID{w.kitchen, w.bathroom, w.floors} {
		assert.NotEqual(t, dave.ID, got.who(t, area))
	}
}

// "That was me": the lost guest's area, place in the order, swaps and ticks are
// the claimer's, whether or not they had a place of their own.
func TestCleaning_TwoPeopleWhoAreOne(t *testing.T) {
	for _, both := range []bool{true, false} {
		w := newCleaningWorld(t)
		if !both {
			body := w.whole()
			body["everyone"], body["people"] = false, []uuid.UUID{w.alice.ID, w.bob.ID}
			w.save(t, body, http.StatusNoContent)
			w.daysLater(t, 7) // a change counts from the next swap on
		}
		first := w.read(t)
		counters := first.chore(t, w.kitchen).PendingAssignment
		w.as(w.bob).tick(t, w.counters, counters.ID, http.StatusOK)
		w.ask(t, http.MethodPut, "/swaps/"+uuid.NewString(), map[string]any{"week_on": first.Plan.SwapsOn, "a": w.alice.ID, "b": w.bob.ID}, http.StatusNoContent)

		claims := claimWorld{
			seniorityWorld: seniorityWorld{group: w.group, alice: w.alice, bob: w.bob, carol: w.carol},
			svc:            services.NewMemberClaimService(repositories.NewMemberClaimRepository(testDB), newTestFinanceRepo(), newTestGroupRepo()),
		}
		claims.claims = chi.NewRouter()
		claims.claims.Use(testAuthMiddleware)
		claims.claims.Route("/api/v1", NewMemberClaimHandler(claims.svc).RegisterRoutes)
		claims.setGuest(t, w.bob, 3*time.Hour)
		require.Equal(t, http.StatusCreated, claims.claim(t, generateTestToken(w.carol.ID), w.bob).code)
		require.Equal(t, http.StatusNoContent, claims.confirm(t, w.tok, w.bob).code)

		one := map[uuid.UUID]bool{w.alice.ID: true, w.carol.ID: true}
		for week := range 4 {
			got := w.read(t)
			assert.ElementsMatch(t, []uuid.UUID{w.alice.ID, w.carol.ID}, got.Plan.People, "both %v, week %d", both, week)
			for _, area := range []uuid.UUID{w.kitchen, w.bathroom, w.floors} {
				c := got.chore(t, area)
				assert.True(t, one[got.who(t, area)], "both %v, week %d", both, week)
				assert.True(t, one[*c.NextAssigneeUserID], "both %v, week %d", both, week)
				if week == 0 && first.who(t, area) != w.bob.ID {
					assert.Equal(t, first.who(t, area), got.who(t, area), "nobody else's week changes")
				}
			}
			for _, s := range got.Plan.Swaps {
				assert.NotContains(t, []uuid.UUID{s.A, s.B}, w.bob.ID)
			}
			if week == 0 {
				parts := got.chore(t, w.kitchen).Subtasks
				at := slices.IndexFunc(parts, func(p models.ChorePart) bool { return p.ID == w.counters })
				require.NotNil(t, parts[at].TickedBy)
				assert.Equal(t, w.carol.ID, *parts[at].TickedBy)
			}
			w.daysLater(t, 7)
		}
	}
}

// Somebody deletes their account, or everything of the household goes: the
// plan goes on without them, or goes with it.
func TestCleaning_AnAccountIsDeleted(t *testing.T) {
	w := newCleaningWorld(t)
	w.as(w.bob).ask(t, http.MethodPut, "/swaps/"+uuid.NewString(), map[string]any{"week_on": awayDay(5), "a": w.alice.ID, "b": w.bob.ID}, http.StatusNoContent)
	auth, _ := newAuthRouter(t)
	requireStatus(t, execRequest(t, auth, http.MethodDelete, "/api/v1/auth/me", nil, generateTestToken(w.bob.ID)), http.StatusNoContent)
	for range 3 {
		got := w.read(t)
		assert.ElementsMatch(t, []uuid.UUID{w.alice.ID, w.carol.ID}, got.Plan.People)
		for _, area := range []uuid.UUID{w.kitchen, w.bathroom, w.floors} {
			assert.NotEqual(t, w.bob.ID, got.who(t, area))
			assert.NotEqual(t, w.bob.ID, *got.chore(t, area).NextAssigneeUserID)
		}
		w.daysLater(t, 7)
	}

	requireStatus(t, execRequest(t, auth, http.MethodDelete, "/api/v1/auth/me", nil, generateTestToken(w.carol.ID)), http.StatusNoContent)
	got := w.read(t)
	assert.Equal(t, []uuid.UUID{w.alice.ID}, got.Plan.People)
	assert.Equal(t, w.alice.ID, got.who(t, w.kitchen), "one person has it all")

	groups, _ := newGroupRouter(t)
	requireStatus(t, execRequest(t, groups, http.MethodDelete, "/api/v1/groups/"+w.group.ID.String(), nil, w.tok), http.StatusNoContent)
	var left int
	require.NoError(t, testDB.QueryRow(context.Background(), "SELECT (SELECT count(*) FROM cleaning_plans) + (SELECT count(*) FROM cleaning_swaps)").Scan(&left))
	assert.Zero(t, left)
}

// A change leaves this week as it is; an area taken out is gone at once, one
// that is new begins with the next swap.
func TestCleaning_Changed(t *testing.T) {
	w := newCleaningWorld(t)
	first := w.read(t)
	hall := uuid.New()
	w.as(w.bob).save(t, map[string]any{
		"every_weeks": 2, "share": true, "removed_areas": []uuid.UUID{w.floors}, "removed_parts": []uuid.UUID{w.stove},
		"areas": []map[string]any{{"id": w.kitchen, "name": "Kitchen and pantry", "position": 0}, {"id": hall, "name": "Hall", "position": 2}},
	}, http.StatusNoContent)
	got := w.read(t)
	assert.Equal(t, 2, got.Plan.EveryWeeks)
	assert.Equal(t, awayDay(5), got.Plan.SwapsOn, "this week stays as it is")
	assert.Equal(t, first.who(t, w.kitchen), got.who(t, w.kitchen))
	assert.Equal(t, "Kitchen and pantry", got.chore(t, w.kitchen).Chore.Name)
	assert.Len(t, got.chore(t, w.kitchen).Subtasks, 1)
	assert.Nil(t, got.chore(t, hall).PendingAssignment)
	require.Len(t, got.Plan.Areas, 3)
	assert.False(t, slices.ContainsFunc(got.Chores, func(c models.CurrentChore) bool { return c.Chore.ID == w.floors }))
	w.daysLater(t, 7)
	got = w.read(t)
	assert.NotNil(t, got.chore(t, hall).PendingAssignment)
	assert.Equal(t, awayDay(12), got.Plan.SwapsOn, "two weeks from its start")

	// An app that knows no plan edits, puts away and deletes areas.
	w.send(t, http.MethodPatch, hall.String(), map[string]any{"name": "Entrance", "frequency": "daily"}, http.StatusOK)
	got = w.read(t)
	assert.Equal(t, "Entrance", got.chore(t, hall).Chore.Name)
	assert.Equal(t, "weekly", got.chore(t, hall).Chore.Frequency)
	w.send(t, http.MethodDelete, hall.String(), nil, http.StatusNoContent)
	w.send(t, http.MethodPatch, w.bathroom.String(), map[string]any{"is_active": false}, http.StatusOK)
	assert.Len(t, w.read(t).Plan.Areas, 1)
}

// The morning the plan swaps, everyone hears once what is theirs from then on,
// both of two who share an area, together with the chores of that day.
func TestCleaning_TheMorningOfTheSwap(t *testing.T) {
	w := cleaningWorld{choreTurnsWorld: newChoreTurnsWorld(t), id: uuid.New(), kitchen: uuid.New(), bathroom: uuid.New(), floors: uuid.New(), counters: uuid.New(), stove: uuid.New()}
	householdAtNine(t, w.group.ID)
	dishes := w.createChore(t, map[string]any{"name": "Dishes", "frequency": "daily", "assignment_type": "round-robin"})
	_, err := testDB.Exec(context.Background(), `UPDATE chore_assignments SET due_date = now() WHERE status = 'pending'`)
	require.NoError(t, err)
	var today time.Time
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT (now() AT TIME ZONE time_zone)::date FROM groups WHERE id = $1`, w.group.ID).Scan(&today))
	body := w.whole()
	body["share"], body["areas"] = true, body["areas"].([]map[string]any)[:2]
	body["week_on"], body["swaps_on"] = today.Format(time.DateOnly), today.AddDate(0, 0, 7).Format(time.DateOnly)
	w.save(t, body, http.StatusNoContent)
	got := w.read(t)
	require.Len(t, append(got.chore(t, w.kitchen).PendingAssignment.SharedWith, got.chore(t, w.bathroom).PendingAssignment.SharedWith...), 1)
	doer := w.holder(t, dishes)

	said := map[uuid.UUID][]models.NotificationPayload{}
	for range 2 {
		jobs.NewChoreReminderWithDispatcher(testDB, dispatchTo(func(user uuid.UUID, p models.NotificationPayload) { said[user] = append(said[user], p) }), logger.New("test")).Run()
	}
	for _, user := range []*models.User{w.alice, w.bob, w.carol} {
		require.Len(t, said[user.ID], 1, user.Email)
		words := said[user.ID][0].Copy
		if user.ID == doer {
			assert.Equal(t, models.NotificationTemplateChoresAndAreaToday, words.Template)
			assert.Equal(t, "Dishes", words.Params["chore_names"])
		} else {
			assert.Equal(t, models.NotificationTemplateAreaToday, words.Template)
		}
		assert.NotEmpty(t, words.Params["area_names"])
	}
}

type dispatchTo func(uuid.UUID, models.NotificationPayload)

func (d dispatchTo) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

func (d dispatchTo) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, _, _, _ string, p models.NotificationPayload) error {
	for _, id := range users {
		d(id, p)
	}
	return nil
}

// The calendar has one's own area where its week begins and nobody else's; the
// feed says who made and changed the plan to an app that asks.
func TestCleaning_CalendarAndFeed(t *testing.T) {
	w := newCleaningWorld(t)
	got := w.read(t)
	calendar, _ := newCalendarRouter(t)
	rec := execRequest(t, calendar, http.MethodGet, "/calendar?group_id="+w.group.ID.String()+"&from="+awayDay(-3)+"&to="+awayDay(18), nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var answer struct {
		Events []models.CalendarEvent `json:"events"`
	}
	parseJSONResponse(t, rec, &answer)
	require.Len(t, answer.Events, 3, "one line a week")
	for i, e := range answer.Events {
		assert.Equal(t, awayDay(-2+7*i), e.Date.UTC().Format(time.DateOnly))
		assert.Equal(t, w.alice.ID, e.Chore.UserID)
		require.NotNil(t, e.Chore.CleaningPlanID)
	}
	assert.Equal(t, w.alice.ID, got.who(t, answer.Events[0].Chore.ChoreID))
	assert.Equal(t, w.alice.ID, *got.chore(t, answer.Events[1].Chore.ChoreID).NextAssigneeUserID)

	w.as(w.bob).save(t, map[string]any{"every_weeks": 2}, http.StatusNoContent)
	w.as(w.bob).save(t, map[string]any{"every_weeks": 4}, http.StatusNoContent)
	w.as(w.carol).ask(t, http.MethodPut, "/swaps/"+uuid.NewString(), map[string]any{"week_on": awayDay(-2), "a": w.alice.ID, "b": w.carol.ID}, http.StatusNoContent)
	feed := func(include string) (lines []string) {
		router, _ := newActivityRouter(t)
		rec := execRequest(t, router, http.MethodGet, "/activity?limit=20&group_id="+w.group.ID.String()+"&include="+include, nil, w.tok)
		requireStatus(t, rec, http.StatusOK)
		var got struct {
			Events []models.ActivityEvent `json:"events"`
		}
		parseJSONResponse(t, rec, &got)
		for _, e := range got.Events {
			if e.EntityType == "cleaning_plan" {
				line := string(e.Type) + " by " + w.name(*e.UserID)
				if e.TargetUserID != nil {
					line += " with " + w.name(*e.TargetUserID)
				}
				lines = append(lines, line)
			} else if e.Type != models.ActivityTypeMemberJoined {
				t.Errorf("unexpected line %s", e.Type)
			}
		}
		return lines
	}
	assert.Equal(t, []string{"cleaning_plan_swapped by carol with alice", "cleaning_plan_changed by bob", "cleaning_plan_started by alice"}, feed("household,cleaning_plan"))
	assert.Empty(t, feed("household"))

	export, err := repositories.NewDataExportRepository(testDB).Export(context.Background(), w.alice.ID, time.Now())
	require.NoError(t, err)
	told, err := json.Marshal(export)
	require.NoError(t, err)
	assert.Contains(t, string(told), `"cleaning_plans":[{`)
}

func (w cleaningWorld) name(id uuid.UUID) string {
	return map[uuid.UUID]string{w.alice.ID: "alice", w.bob.ID: "bob", w.carol.ID: "carol"}[id]
}

// A chore that says the same rests while the plan runs, and is back when it
// stops; stopping can be taken back.
func TestCleaning_StoppedAndStartedAgain(t *testing.T) {
	w := cleaningWorld{choreTurnsWorld: newChoreTurnsWorld(t), id: uuid.New(), kitchen: uuid.New(), bathroom: uuid.New(), floors: uuid.New(), counters: uuid.New(), stove: uuid.New()}
	chore := w.createChore(t, map[string]any{"name": "Clean the bathroom", "frequency": "weekly", "assignment_type": "round-robin"})
	body := w.whole()
	body["takes"] = []uuid.UUID{chore.ID}
	w.save(t, body, http.StatusNoContent)
	got := w.read(t)
	resting := got.chore(t, chore.ID)
	assert.Nil(t, resting.PendingAssignment)
	require.NotNil(t, resting.Chore.RestsIn)
	assert.NotContains(t, w.plan(t, ""), "Clean the bathroom")
	who := got.who(t, w.kitchen)

	w.as(w.carol).ask(t, http.MethodDelete, "", nil, http.StatusNoContent)
	w.as(w.carol).ask(t, http.MethodDelete, "", nil, http.StatusNoContent)
	got = w.read(t)
	assert.Nil(t, got.Plan)
	require.Len(t, got.Chores, 1)
	assert.Nil(t, got.Chores[0].Chore.RestsIn)
	assert.NotNil(t, got.Chores[0].PendingAssignment)

	w.as(w.carol).save(t, map[string]any{}, http.StatusNoContent)
	got = w.read(t)
	require.NotNil(t, got.Plan)
	assert.Equal(t, who, got.who(t, w.kitchen))
	assert.NotNil(t, got.chore(t, chore.ID).Chore.RestsIn)
}

// The bins were collected whether or not somebody put them out: a day later
// it is the next person's turn, for the next time.
func TestChore_BinsMakeRoomForTheNextTime(t *testing.T) {
	w := newChoreTurnsWorld(t)
	bins := w.createChore(t, map[string]any{"name": "Take out the bins", "frequency": "weekly", "assignment_type": "round-robin"})
	windows := w.createChore(t, map[string]any{"name": "Windows", "frequency": "weekly", "assignment_type": "round-robin"})
	_, err := testDB.Exec(context.Background(), `UPDATE chores SET start_date = start_date - INTERVAL '60 days'`)
	require.NoError(t, err)
	age := func(days int) {
		_, err := testDB.Exec(context.Background(), `UPDATE chore_assignments SET due_date = date_trunc('day', NOW() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC' - make_interval(days => $1) WHERE status = 'pending'`, days)
		require.NoError(t, err)
	}
	age(0)
	first := w.plan(t, "plan")["Take out the bins"]
	turn := first.PendingAssignment.ID
	assert.Equal(t, turn, w.plan(t, "plan")["Take out the bins"].PendingAssignment.ID, "their day is not over")
	age(1)
	_, passed := turnDays(t)
	assert.Equal(t, 1, passed)
	_, passed = turnDays(t)
	assert.Zero(t, passed)
	got := w.plan(t, "plan")["Take out the bins"]
	assert.NotEqual(t, first.PendingAssignment.UserID, got.PendingAssignment.UserID)
	assert.Equal(t, *first.NextAssigneeUserID, got.PendingAssignment.UserID)
	assert.Equal(t, awayDay(6), got.PendingAssignment.DueDate.UTC().Format(time.DateOnly))
	assert.Equal(t, awayDay(-1), w.plan(t, "plan")["Windows"].PendingAssignment.DueDate.UTC().Format(time.DateOnly), "windows wait")
	_ = windows

	// They were put out on their day by somebody without a connection.
	w.as(w.member(first.PendingAssignment.UserID)).send(t, http.MethodPost,
		bins.ID.String()+"/complete?assignment_id="+turn.String()+"&completed_at="+url.QueryEscape(time.Now().Add(-26*time.Hour).UTC().Format(time.RFC3339)),
		map[string]any{}, http.StatusNoContent)
	after := w.plan(t, "plan")["Take out the bins"]
	assert.Equal(t, got.PendingAssignment.ID, after.PendingAssignment.ID)
	require.Len(t, after.Marks, 1)

	// Nobody looked for three weeks, and the job did not run: once, not thrice.
	age(20)
	after = w.plan(t, "")["Take out the bins"]
	assert.Equal(t, awayDay(1), after.PendingAssignment.DueDate.UTC().Format(time.DateOnly))
}
