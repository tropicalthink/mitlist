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
// ago and has written a recipe since. Alice wrote one this week.
func newDigestWorld(t *testing.T) (recipeVisWorld, *models.User) {
	t.Helper()
	w := newRecipeVisWorld(t)
	carol := createTestUser(t, "carol-digest@example.com", "password123!")
	addTestMembership(t, w.flat1.ID, carol.ID, "member")
	_, err := testDB.Exec(context.Background(),
		`UPDATE group_memberships SET left_at = now() - interval '10 days' WHERE group_id = $1 AND user_id = $2`,
		w.flat1.ID, carol.ID)
	require.NoError(t, err)
	w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	w.recipe(t, carol, "Carol's stew", nil)
	_, err = testDB.Exec(context.Background(), `UPDATE groups SET time_zone = 'UTC' WHERE id = $1`, w.flat1.ID)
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

// The weekly push says the number the summary screen it opens shows: what a
// former member does after leaving is not the household's activity.
func TestWeeklyDigest_CountsWhatTheSummaryScreenShows(t *testing.T) {
	w, _ := newDigestWorld(t)

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	summary, err := services.NewWeeklySummaryService(repositories.NewWeeklySummaryRepository(testDB), newTestGroupRepo()).
		GetWeeklySummary(context.Background(), w.alice, w.flat1.ID, "")
	require.NoError(t, err)
	require.Equal(t, 1, summary.Total)
	// The email subject and body (the app redraws its own copy).
	assert.Equal(t, "Weekly summary", digest.titles[w.flat1.ID])
	assert.Equal(t, "Flat 1 had 1 activity this week", digest.bodies[w.flat1.ID])
}

// Someone in two households gets one digest from each, and each says which
// household it is about: two identical "Your household had ..." emails left
// them guessing.
func TestWeeklyDigest_NamesTheHousehold(t *testing.T) {
	w, _ := newDigestWorld(t)
	_, err := testDB.Exec(context.Background(), `UPDATE groups SET time_zone = 'UTC' WHERE id = $1`, w.flat2.ID)
	require.NoError(t, err)
	w.recipe(t, w.alice, "Pie", &w.flat2.ID)

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	require.Contains(t, digest.bodies, w.flat1.ID)
	require.Contains(t, digest.bodies, w.flat2.ID)
	assert.True(t, strings.HasPrefix(digest.bodies[w.flat1.ID], "Flat 1 had "), digest.bodies[w.flat1.ID])
	assert.True(t, strings.HasPrefix(digest.bodies[w.flat2.ID], "Flat 2 had "), digest.bodies[w.flat2.ID])
	assert.NotEqual(t, digest.bodies[w.flat1.ID], digest.bodies[w.flat2.ID])
}

// A housemate whose app is in German gets the digest email in German, and
// it still says which household it is about: the German copy said only "Dein
// Haushalt", so someone in two households got two identical emails again.
func TestWeeklyDigest_GermanEmailNamesTheHousehold(t *testing.T) {
	w, _ := newDigestWorld(t)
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
	assert.Equal(t, "Wochenübersicht", got.subject)
	assert.Equal(t, "Flat 1 hatte diese Woche 1 Aktivität", got.body)
}

// Without the dispatcher the job pushes member by member; someone who has
// left the household gets nothing.
func TestWeeklyDigest_PushesOnlyCurrentMembers(t *testing.T) {
	w, carol := newDigestWorld(t)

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

	digest := newDigestRecorder()
	jobs.NewWeeklySummaryWithDispatcher(testDB, digest, logger.New("test")).WithClock(digestMorning).Run()

	assert.Equal(t, "Flat 1 had 1 activity this week", digest.bodies[w.flat1.ID])
	assert.NotContains(t, digest.bodies, w.flat2.ID, "Flat 2 got a digest for Alice's private recipe")

	summaries := services.NewWeeklySummaryService(repositories.NewWeeklySummaryRepository(testDB), newTestGroupRepo())
	for group, want := range map[uuid.UUID]int{w.flat1.ID: 1, w.flat2.ID: 0} {
		summary, err := summaries.GetWeeklySummary(context.Background(), w.alice, group, "")
		require.NoError(t, err)
		assert.Equal(t, want, summary.Total, "weekly summary of %s", group)
	}
}
