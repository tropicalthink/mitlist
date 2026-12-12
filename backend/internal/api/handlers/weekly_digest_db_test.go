package handlers

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type digestRecorder struct {
	titles map[uuid.UUID]string
	bodies map[uuid.UUID]string
	pushed map[uuid.UUID]bool
}

func newDigestRecorder() *digestRecorder {
	return &digestRecorder{titles: map[uuid.UUID]string{}, bodies: map[uuid.UUID]string{}, pushed: map[uuid.UUID]bool{}}
}

func (d *digestRecorder) DispatchToGroup(_ context.Context, groupID, _ uuid.UUID, _, title, body string, _ models.NotificationPayload) error {
	d.titles[groupID] = title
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
	_, err = testDB.Exec(context.Background(), `UPDATE groups SET time_zone = 'UTC' WHERE id = $1`, w.flat1.ID)
	require.NoError(t, err)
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

// digestMorning is the next Monday 09:30 UTC, when the summary goes out to a
// household on UTC; the week it looks back on still holds what the test
// just wrote.
func digestMorning() time.Time {
	now := time.Now().UTC()
	days := (int(time.Monday) - int(now.Weekday()) + 7) % 7
	monday := time.Date(now.Year(), now.Month(), now.Day()+days, 9, 30, 0, 0, time.UTC)
	if monday.Before(now) {
		monday = monday.AddDate(0, 0, 7)
	}
	return monday
}

// What the week comes to, read from the database: the week behind and the
// week ahead of at, in the household's days.
func TestWeekStory_ReadsTheWeekBehindAndAhead(t *testing.T) {
	at := digestMorning()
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

// The Monday push says the week in things, what got done and what is
// coming, and names the household it is about.
func TestWeeklyDigest_SaysTheWeek(t *testing.T) {
	at := digestMorning()
	w, _ := newDigestWorld(t, at)

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	assert.Equal(t, "Your week in Flat 1", digest.titles[w.flat1.ID])
	body := digest.bodies[w.flat1.ID]
	assert.Contains(t, body, "1 thing bought")
	assert.Contains(t, body, "1 meal on the plan")
	assert.Contains(t, body, "Rent due "+at.AddDate(0, 0, 2).Weekday().String())
	assert.NotContains(t, body, "activit")
}

// Someone in two households gets one digest from each, and each says which
// household it is about: two identical emails left them guessing.
func TestWeeklyDigest_NamesTheHousehold(t *testing.T) {
	at := digestMorning()
	w, _ := newDigestWorld(t, at)
	ctx := context.Background()
	_, err := testDB.Exec(ctx, `UPDATE groups SET time_zone = 'UTC' WHERE id = $1`, w.flat2.ID)
	require.NoError(t, err)
	w.recipe(t, w.alice, "Pie", &w.flat2.ID)
	_, err = testDB.Exec(ctx,
		`INSERT INTO purchase_history (group_id, purchased_at) VALUES ($1, $2::timestamptz - interval '1 day')`, w.flat2.ID, at)
	require.NoError(t, err)

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	assert.Equal(t, "Your week in Flat 1", digest.titles[w.flat1.ID])
	assert.Equal(t, "Your week in Flat 2", digest.titles[w.flat2.ID])
}

// A housemate whose app is in German gets the digest email in German, and
// it still says which household it is about.
func TestWeeklyDigest_GermanEmailNamesTheHousehold(t *testing.T) {
	at := digestMorning()
	w, _ := newDigestWorld(t, at)
	setUserLanguage(t, w.bob.ID, "de")
	pref := models.DefaultNotificationPreference(w.bob.ID, w.flat1.ID)
	pref.EmailEnabled = true
	require.NoError(t, newTestNotificationRepo().UpsertPreference(context.Background(), pref))

	mail := &lockedMailbox{}
	notif := services.NewNotificationServiceWithMail(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), nil, mail)
	jobs.NewWeeklySummaryWithDispatcher(testDB, notif, logger.New("test")).WithClock(digestMorning).Run()

	require.Eventually(t, func() bool { return len(mail.sent()) > 0 }, 5*time.Second, 20*time.Millisecond)
	got := mail.sent()[0]
	assert.Equal(t, w.bob.Email, got.to)
	assert.Equal(t, "Deine Woche in Flat 1", got.subject)
	assert.True(t, strings.HasPrefix(got.body, "Letzte Woche: 1 Sache gekauft, 1 Essen auf dem Plan."), got.body)
}

// Without the dispatcher the job pushes member by member; someone who has
// left the household gets nothing.
func TestWeeklyDigest_PushesOnlyCurrentMembers(t *testing.T) {
	w, carol := newDigestWorld(t, digestMorning())

	digest := newDigestRecorder()
	jobs.NewWeeklySummary(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	assert.True(t, digest.pushed[w.alice.ID])
	assert.True(t, digest.pushed[w.bob.ID])
	assert.False(t, digest.pushed[carol.ID], "a former member got the household's weekly digest")
}

// A private recipe is its author's own: it is not activity in any household
// they belong to, as the activity feed already says. Alice is in both flats
// and keeps a private recipe; Flat 2 did nothing else this week.
func TestWeeklyDigest_LeavesPrivateRecipesOut(t *testing.T) {
	w := newRecipeVisWorld(t)
	_, err := testDB.Exec(context.Background(), `UPDATE groups SET time_zone = 'UTC' WHERE id = ANY($1)`, []uuid.UUID{w.flat1.ID, w.flat2.ID})
	require.NoError(t, err)
	w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	w.recipe(t, w.alice, "Diary", nil)
	_, err = testDB.Exec(context.Background(),
		`INSERT INTO purchase_history (group_id, purchased_at) VALUES ($1, $2::timestamptz - interval '1 day')`, w.flat1.ID, digestMorning())
	require.NoError(t, err)

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	assert.Contains(t, digest.bodies[w.flat1.ID], "1 thing bought")
	assert.NotContains(t, digest.bodies, w.flat2.ID, "Flat 2 got a digest for Alice's private recipe")

	summaries := services.NewWeeklySummaryService(repositories.NewWeeklySummaryRepository(testDB), newTestGroupRepo())
	for group, want := range map[uuid.UUID]int{w.flat1.ID: 1, w.flat2.ID: 0} {
		summary, err := summaries.GetWeeklySummary(context.Background(), w.alice, group, "")
		require.NoError(t, err)
		assert.Equal(t, want, summary.Total, "weekly summary of %s", group)
	}
}
