package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type digestRecorder struct {
	bodies map[uuid.UUID]string
	pushed map[uuid.UUID]bool
}

func newDigestRecorder() *digestRecorder {
	return &digestRecorder{bodies: map[uuid.UUID]string{}, pushed: map[uuid.UUID]bool{}}
}

func (d *digestRecorder) DispatchToGroup(_ context.Context, groupID, _ uuid.UUID, _, _, body string, _ models.NotificationPayload) error {
	d.bodies[groupID] = body
	return nil
}

func (d *digestRecorder) DispatchToUsers(context.Context, []uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

func (d *digestRecorder) SendToUser(userID uuid.UUID, _ string) error {
	d.pushed[userID] = true
	return nil
}

func (d *digestRecorder) BroadcastToGroup(uuid.UUID, string) error { return nil }

func (d *digestRecorder) BroadcastToGroupExcluding(uuid.UUID, uuid.UUID, string) error { return nil }

// comingMondayMorning is 09:30 UTC on the next Monday (the test household's
// zone is UTC), so what the world wrote just now is in the week it counts.
func comingMondayMorning() time.Time {
	now := time.Now().UTC()
	at := time.Date(now.Year(), now.Month(), now.Day(), 9, 30, 0, 0, time.UTC)
	for at.Weekday() != time.Monday || at.Before(now) {
		at = at.AddDate(0, 0, 1)
	}
	return at
}

// newDigestWorld is Flat 1 with Alice and Bob, plus Carol, who left ten days
// ago and has written a recipe since. In the week before at Flat 1 bought one
// thing and had soup on the plan; its rent is due two days after at.
func newDigestWorld(t *testing.T, at time.Time) (recipeVisWorld, *models.User) {
	t.Helper()
	w := newRecipeVisWorld(t)
	carol := createTestUser(t, "carol-digest@example.com", "password123!")
	addTestMembership(t, w.flat1.ID, carol.ID, "member")
	ctx := context.Background()
	_, err := testDB.Exec(ctx,
		`UPDATE group_memberships SET left_at = now() - interval '10 days' WHERE group_id = $1 AND user_id = $2`,
		w.flat1.ID, carol.ID)
	require.NoError(t, err)
	soup := w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	w.recipe(t, carol, "Carol's stew", nil)
	_, err = testDB.Exec(ctx,
		`INSERT INTO meal_plans (group_id, date, slot, recipe_id) VALUES ($1, ($2::timestamptz AT TIME ZONE 'UTC')::date - 1, 'dinner', $3)`,
		w.flat1.ID, at, soup.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx,
		`INSERT INTO purchase_history (group_id, purchased_at) VALUES ($1, $2::timestamptz - interval '1 day')`,
		w.flat1.ID, at)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx,
		`INSERT INTO recurring_expenses (group_id, payer_id, amount, description, category, frequency, next_due)
		 VALUES ($1, $2, 120000, 'Rent', 'rent', 'monthly', $3::timestamptz + interval '2 days')`,
		w.flat1.ID, w.alice.ID, at)
	require.NoError(t, err)
	return w, carol
}

// What the week comes to, read from the database: the week behind and the
// week ahead of at, in the household's days.
func TestWeekStory_ReadsTheWeekBehindAndAhead(t *testing.T) {
	at := comingMondayMorning()
	w, _ := newDigestWorld(t, at)

	story, err := repositories.LoadWeekStory(context.Background(), testDB, w.flat1.ID, at, "UTC")
	require.NoError(t, err)

	assert.Equal(t, 1, story.ItemsBought)
	assert.Equal(t, 1, story.MealsHad)
	assert.Zero(t, story.MealsAhead)
	require.Len(t, story.BillsAhead, 1)
	assert.Equal(t, "Rent", story.BillsAhead[0].Name)
	assert.Equal(t, at.AddDate(0, 0, 2).Format("2006-01-02"), story.BillsAhead[0].Due)
}

// The Monday push says the week in things: what got done, what is coming.
func TestWeeklyDigest_SaysTheWeek(t *testing.T) {
	at := comingMondayMorning()
	w, _ := newDigestWorld(t, at)

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).RunAt(at)

	body := digest.bodies[w.flat1.ID]
	assert.Contains(t, body, "1 thing bought")
	assert.Contains(t, body, "1 meal on the plan")
	assert.Contains(t, body, "Rent due "+at.AddDate(0, 0, 2).Weekday().String())
	assert.NotContains(t, body, "activit")
}

// Without the dispatcher the job pushes member by member; someone who has
// left the household gets nothing.
func TestWeeklyDigest_PushesOnlyCurrentMembers(t *testing.T) {
	at := comingMondayMorning()
	w, carol := newDigestWorld(t, at)

	digest := newDigestRecorder()
	jobs.NewWeeklySummary(testDB, digest, logger.New("test")).RunAt(at)

	assert.True(t, digest.pushed[w.alice.ID])
	assert.True(t, digest.pushed[w.bob.ID])
	assert.False(t, digest.pushed[carol.ID], "a former member got the household's weekly digest")
}
