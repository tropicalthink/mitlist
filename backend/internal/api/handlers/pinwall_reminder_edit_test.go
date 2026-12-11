package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// A note's reminder can be set, moved and cleared after the note exists,
// through the same edit that changes its text. A field left out of the edit
// leaves the reminder as it was.

func (f pinwallLinkFixture) edit(t *testing.T, postID string, body map[string]any) *models.PinwallPost {
	t.Helper()
	body["group_id"] = f.group.ID.String()
	rec := execRequest(t, f.router, "PUT", "/pinwall/posts/"+postID, body, f.token)
	requireStatus(t, rec, 200)
	var out models.PinwallPost
	parseJSONResponse(t, rec, &out)
	return &out
}

func (f pinwallLinkFixture) stored(t *testing.T, postID string) *models.PinwallPost {
	t.Helper()
	p, err := f.pinRepo.GetPostByID(context.Background(), uuid.MustParse(postID))
	require.NoError(t, err)
	return p
}

// reminderJob runs the real reminder job against the test database, with
// the real notification service delivering into the inbox.
func reminderJob() *jobs.PinwallReminder {
	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	return jobs.NewPinwallReminderWithDispatcher(testDB, notif, logger.New("test"))
}

func (f pinwallLinkFixture) remindersInInbox(t *testing.T) int {
	t.Helper()
	var n int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT count(*) FROM notifications WHERE user_id = $1 AND type = $2`,
		f.user.ID, models.NotificationTypePinwallReminder).Scan(&n))
	return n
}

func TestPinwallUpdate_SetsMovesAndClearsAReminder(t *testing.T) {
	f := newPinwallLinkFixture(t)
	created := f.create(t, map[string]any{"content": "plumber friday"})

	first := time.Now().UTC().Add(2 * time.Hour).Truncate(time.Second)
	got := f.edit(t, created.ID, map[string]any{"remind_at": first.Format(time.RFC3339)})
	require.NotNil(t, got.RemindAt)
	require.True(t, got.RemindAt.Equal(first))
	require.True(t, f.stored(t, created.ID).RemindAt.Equal(first))

	moved := first.Add(24 * time.Hour)
	f.edit(t, created.ID, map[string]any{"remind_at": moved.Format(time.RFC3339)})
	require.True(t, f.stored(t, created.ID).RemindAt.Equal(moved))

	// An edit that does not mention the reminder keeps it.
	f.edit(t, created.ID, map[string]any{"content": "plumber saturday"})
	stored := f.stored(t, created.ID)
	require.Equal(t, "plumber saturday", stored.Content)
	require.True(t, stored.RemindAt.Equal(moved))

	got = f.edit(t, created.ID, map[string]any{"remind_at": nil})
	require.Nil(t, got.RemindAt)
	require.Nil(t, f.stored(t, created.ID).RemindAt)
}

func TestPinwallUpdate_ANewTimeSendsASentReminderAgain(t *testing.T) {
	f := newPinwallLinkFixture(t)
	due := time.Now().UTC().Add(-10 * time.Minute).Truncate(time.Second)
	created := f.create(t, map[string]any{"content": "bins out", "remind_at": due.Format(time.RFC3339)})

	job := reminderJob()
	job.Run()
	require.NotNil(t, f.stored(t, created.ID).ReminderSentAt)
	require.Equal(t, 1, f.remindersInInbox(t))

	// Moved to a new time (here one that is already due, so the job can
	// send it now): the note reminds again.
	again := due.Add(5 * time.Minute)
	got := f.edit(t, created.ID, map[string]any{"remind_at": again.Format(time.RFC3339)})
	require.Nil(t, got.ReminderSentAt, "the new time is still to be sent")
	require.Nil(t, f.stored(t, created.ID).ReminderSentAt)

	job.Run()
	require.NotNil(t, f.stored(t, created.ID).ReminderSentAt)
	require.Equal(t, 2, f.remindersInInbox(t), "the second reminder reaches the inbox as a reminder of its own")
}

func TestPinwallUpdate_TheSameTimeDoesNotSendAgain(t *testing.T) {
	f := newPinwallLinkFixture(t)
	due := time.Now().UTC().Add(-10 * time.Minute).Truncate(time.Second)
	created := f.create(t, map[string]any{"content": "bins out", "remind_at": due.Format(time.RFC3339)})
	reminderJob().Run()
	sentAt := f.stored(t, created.ID).ReminderSentAt
	require.NotNil(t, sentAt)

	// The editor sends the whole note back, its reminder included.
	got := f.edit(t, created.ID, map[string]any{"content": "bins out tonight", "remind_at": due.Format(time.RFC3339)})
	require.NotNil(t, got.ReminderSentAt)
	reminderJob().Run()
	require.NotNil(t, f.stored(t, created.ID).ReminderSentAt)
	require.Equal(t, 1, f.remindersInInbox(t))
}

func TestPinwallUpdate_ClearingASentReminderForgetsIt(t *testing.T) {
	f := newPinwallLinkFixture(t)
	due := time.Now().UTC().Add(-10 * time.Minute).Truncate(time.Second)
	created := f.create(t, map[string]any{"content": "bins out", "remind_at": due.Format(time.RFC3339)})
	reminderJob().Run()

	got := f.edit(t, created.ID, map[string]any{"remind_at": nil})
	require.Nil(t, got.RemindAt)
	require.Nil(t, got.ReminderSentAt)
	stored := f.stored(t, created.ID)
	require.Nil(t, stored.RemindAt)
	require.Nil(t, stored.ReminderSentAt)
}

// rescheduleWhileSending moves the note's reminder while the job is
// delivering the old one, like a housemate editing the note at that minute.
type rescheduleWhileSending struct {
	jobs.ReliableNotificationDispatcher
	during func()
}

func (d rescheduleWhileSending) DispatchToGroupAndWait(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	d.during()
	return d.ReliableNotificationDispatcher.DispatchToGroupAndWait(ctx, groupID, actorID, nType, title, body, payload)
}

func TestPinwallUpdate_AReminderMovedWhileTheOldOneGoesOutStillComes(t *testing.T) {
	f := newPinwallLinkFixture(t)
	due := time.Now().UTC().Add(-10 * time.Minute).Truncate(time.Second)
	created := f.create(t, map[string]any{"content": "bins out", "remind_at": due.Format(time.RFC3339)})

	later := time.Now().UTC().Add(3 * time.Hour).Truncate(time.Second)
	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	job := jobs.NewPinwallReminderWithDispatcher(testDB, rescheduleWhileSending{
		ReliableNotificationDispatcher: notif,
		during: func() {
			f.edit(t, created.ID, map[string]any{"remind_at": later.Format(time.RFC3339)})
		},
	}, logger.New("test"))
	job.Run()

	stored := f.stored(t, created.ID)
	require.True(t, stored.RemindAt.Equal(later))
	require.Nil(t, stored.ReminderSentAt, "the new time has not been sent yet")
}

func TestPinwallUpdate_RefusesAReminderThatIsNotATime(t *testing.T) {
	f := newPinwallLinkFixture(t)
	created := f.create(t, map[string]any{"content": "plumber friday"})

	for _, bad := range []any{"friday", 1734000000, true, map[string]any{"at": "x"}} {
		rec := execRequest(t, f.router, "PUT", "/pinwall/posts/"+created.ID,
			map[string]any{"group_id": f.group.ID.String(), "remind_at": bad}, f.token)
		requireStatus(t, rec, 400)
	}
	require.Nil(t, f.stored(t, created.ID).RemindAt)
}

func TestPinwallUpdate_AReminderOnlyForMembers(t *testing.T) {
	f := newPinwallLinkFixture(t)
	created := f.create(t, map[string]any{"content": "plumber friday"})

	stranger := createTestUser(t, "stranger-reminder@example.com", "Password123!")
	rec := execRequest(t, f.router, "PUT", "/pinwall/posts/"+created.ID, map[string]any{
		"group_id":  f.group.ID.String(),
		"remind_at": time.Now().UTC().Add(time.Hour).Format(time.RFC3339),
	}, generateTestToken(stranger.ID))
	requireStatus(t, rec, 403)
	require.Nil(t, f.stored(t, created.ID).RemindAt)
}
