package handlers

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// householdAtNine moves the household to a zone whose clock reads 09:xx now,
// the hour its chore reminders go out.
func householdAtNine(t *testing.T, groupID uuid.UUID) {
	t.Helper()
	east := (9 - time.Now().UTC().Hour() + 24) % 24
	if east > 14 {
		east -= 24
	}
	zone := "UTC"
	if east != 0 {
		zone = fmt.Sprintf("Etc/GMT%+d", -east) // Etc/ names count west as positive
	}
	_, err := testDB.Exec(context.Background(), `UPDATE groups SET time_zone = $1 WHERE id = $2`, zone, groupID)
	require.NoError(t, err)
}

// A turn that was reminded and then moved to another time is reminded again,
// once, and when it is handed to a housemate the reminder reaches them. Before,
// a turn was reminded once in its life: after a reschedule, a reassignment or
// an undo nobody heard of it again.
func TestChoreReminder_RescheduledTurnIsRemindedAgain(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "remind-admin@example.com", "Password123!")
	sam := createTestUser(t, "remind-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Reminder House")
	requireStatus(t, joinViaAPI(t, router, samTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	householdAtNine(t, gid)

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	remind := func() {
		for i := 0; i < 2; i++ {
			jobs.NewChoreReminderWithDispatcher(testDB, notif, logger.New("test")).Run()
		}
	}
	reschedule := func(body map[string]any) {
		t.Helper()
		rec := execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+choreID.String()+"/pending", body, adminTok)
		requireStatus(t, rec, http.StatusNoContent)
	}

	remind()
	require.Equal(t, 1, householdNotifications(t, admin.ID, gid), "the turn is reminded once")

	reschedule(map[string]any{"due_date": time.Now().UTC().Add(4 * time.Hour).Truncate(time.Second)})
	remind()
	require.Equal(t, 2, householdNotifications(t, admin.ID, gid), "the rescheduled turn is reminded again, once")

	reschedule(map[string]any{"assignee_id": sam.ID})
	remind()
	require.Equal(t, 1, householdNotifications(t, sam.ID, gid), "the reminder reaches whoever the turn was handed to, once")
	require.Equal(t, 2, householdNotifications(t, admin.ID, gid), "nothing more for whoever handed it on")
}

// reminderCounter counts the reminders the job sends.
type reminderCounter struct{ sent int }

func (r *reminderCounter) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

func (r *reminderCounter) DispatchToUsers(context.Context, []uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	r.sent++
	return nil
}

// Undoing a completion puts the turn back as it was, already reminded: no
// second push for it (it would say "due today" for a turn that may be days
// late, and only refresh the old inbox entry).
func TestChoreReminder_UndoneTurnIsNotRemindedAgain(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "undo-remind@example.com", "Password123!")
	tok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, tok, "Undo House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, tok, gid, admin.ID)
	householdAtNine(t, gid)

	reminders := &reminderCounter{}
	remind := func() {
		jobs.NewChoreReminderWithDispatcher(testDB, reminders, logger.New("test")).Run()
	}
	remind()
	require.Equal(t, 1, reminders.sent, "the turn is reminded once")

	rec := execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/complete", map[string]any{}, tok)
	require.Less(t, rec.Code, 300, rec.Body.String())
	rec = execRequest(t, choreRouter, "POST", "/api/v1/chores/"+choreID.String()+"/undo", nil, tok)
	require.Less(t, rec.Code, 300, rec.Body.String())
	remind()

	require.Equal(t, 1, reminders.sent, "the undone turn was reminded already")
}

// reminderHook runs during the reminder's send, as a housemate's edit
// landing while the push is still going out.
type reminderHook struct {
	sent   int
	during func()
}

func (r *reminderHook) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	r.send()
	return nil
}

func (r *reminderHook) DispatchToUsers(context.Context, []uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	r.send()
	return nil
}

func (r *reminderHook) send() {
	r.sent++
	if r.during != nil {
		during := r.during
		r.during = nil
		during()
	}
}

// A turn handed on while its reminder is going out is reminded again, to
// whoever holds it now: the reminder that went out was for the old holder.
func TestChoreReminder_TurnHandedOnDuringItsReminderIsRemindedAgain(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "race-admin@example.com", "Password123!")
	sam := createTestUser(t, "race-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Race House")
	requireStatus(t, joinViaAPI(t, router, samTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	householdAtNine(t, gid)

	reminders := &reminderHook{during: func() {
		rec := execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+choreID.String()+"/pending",
			map[string]any{"assignee_id": sam.ID}, adminTok)
		requireStatus(t, rec, http.StatusNoContent)
	}}
	for i := 0; i < 2; i++ {
		jobs.NewChoreReminderWithDispatcher(testDB, reminders, logger.New("test")).Run()
	}

	require.Equal(t, 2, reminders.sent, "the old holder's reminder, then the new holder's")
}

// A turn reminded for the first time after its day (handed on from someone
// who left, or reassigned) says it is overdue, not due today.
func TestChoreReminder_OverdueTurnSaysOverdue(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "late-admin@example.com", "Password123!")
	tok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, tok, "Late House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, tok, gid, admin.ID)
	householdAtNine(t, gid)
	_, err := testDB.Exec(context.Background(),
		`UPDATE chore_assignments SET due_date = now() - interval '72 hours' WHERE chore_id = $1 AND status = 'pending'`, choreID)
	require.NoError(t, err)

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	jobs.NewChoreReminderWithDispatcher(testDB, notif, logger.New("test")).Run()

	var title string
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT title FROM notifications WHERE user_id = $1 AND group_id = $2`, admin.ID, gid).Scan(&title))
	require.Equal(t, "Chore overdue", title)
}

// A reminder sent again for the same turn and day (handed away and back)
// shows as new in the inbox, not as the entry read days ago.
func TestChoreReminder_RemindedAgainIsUnread(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "again-admin@example.com", "Password123!")
	sam := createTestUser(t, "again-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, router, adminTok, "Again House")
	requireStatus(t, joinViaAPI(t, router, samTok, mintInviteViaAPI(t, router, adminTok, gid)), http.StatusOK)
	choreID, _ := choreTurnHeldBy(t, choreRouter, adminTok, gid, admin.ID)
	householdAtNine(t, gid)

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	remind := func() { jobs.NewChoreReminderWithDispatcher(testDB, notif, logger.New("test")).Run() }
	handTo := func(id uuid.UUID) {
		t.Helper()
		rec := execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+choreID.String()+"/pending",
			map[string]any{"assignee_id": id}, adminTok)
		requireStatus(t, rec, http.StatusNoContent)
	}

	remind()
	_, err := testDB.Exec(context.Background(),
		`UPDATE notifications SET is_read = true, read_at = now() - interval '2 days', created_at = now() - interval '2 days' WHERE user_id = $1`, admin.ID)
	require.NoError(t, err)
	handTo(sam.ID)
	remind()
	handTo(admin.ID)
	remind()

	var unread int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT count(*) FROM notifications WHERE user_id = $1 AND group_id = $2 AND NOT is_read`, admin.ID, gid).Scan(&unread))
	require.Equal(t, 1, unread, "the reminder sent again is new")
}

// A list reminder set to a new time while the old one is going out still
// goes off at the new time.
func TestListReminder_ResetDuringItsSendStillGoesOff(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "list-race@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), list))
	_, err := testDB.Exec(context.Background(), `UPDATE lists SET remind_at = now() - interval '1 minute' WHERE id = $1`, list.ID)
	require.NoError(t, err)

	reminders := &reminderHook{during: func() {
		rec := execRequest(t, router, "PUT", "/api/v1/lists/"+list.ID.String()+"/reminder",
			map[string]any{"remind_at": time.Now().UTC().Add(time.Hour).Format(time.RFC3339)}, token)
		requireStatus(t, rec, http.StatusOK)
	}}
	jobs.NewListReminderWithDispatcher(testDB, reminders, logger.New("test")).Run()
	require.Equal(t, 1, reminders.sent, "the old reminder went out")

	var pending bool
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT reminder_sent_at IS NULL FROM lists WHERE id = $1`, list.ID).Scan(&pending))
	require.True(t, pending, "the new time is still to come")
}

// flakyPush fails for some people, as a phone that only takes pushes
// signed with other credentials does every time.
type flakyPush struct {
	failFor  map[uuid.UUID]bool
	noDevice map[uuid.UUID]bool
	sent     map[uuid.UUID]int
}

func (p *flakyPush) SendToUser(userID uuid.UUID, payload string) error {
	_, err := p.SendToUserReach(userID, payload)
	return err
}

func (p *flakyPush) SendToUserReach(userID uuid.UUID, _ string) (int, error) {
	switch {
	case p.failFor[userID]:
		return 0, errors.New("SENDER_ID_MISMATCH")
	case p.noDevice[userID]:
		return 0, nil
	}
	p.sent[userID]++
	return 1, nil
}

func (p *flakyPush) BroadcastToGroup(uuid.UUID, string) error { return nil }

func (p *flakyPush) BroadcastToGroupExcluding(uuid.UUID, uuid.UUID, string) error { return nil }

// listDueAgo makes a household list whose reminder was due [ago] ago, with
// the given people in it.
func listDueAgo(t *testing.T, ago time.Duration, people ...uuid.UUID) uuid.UUID {
	t.Helper()
	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: people[0], CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	for _, p := range people {
		addTestMembership(t, group.ID, p, "member")
	}
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), list))
	_, err := testDB.Exec(context.Background(), `UPDATE lists SET remind_at = now() - $2::interval WHERE id = $1`,
		list.ID, fmt.Sprintf("%d seconds", int(ago.Seconds())))
	require.NoError(t, err)
	return list.ID
}

func runListReminder(push *flakyPush) {
	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), push)
	jobs.NewListReminderWithDispatcher(testDB, notif, logger.New("test")).Run()
}

func listReminderPending(t *testing.T, listID uuid.UUID) bool {
	t.Helper()
	var pending bool
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT reminder_sent_at IS NULL FROM lists WHERE id = $1`, listID).Scan(&pending))
	return pending
}

// One housemate's phone that never takes a push does not make the reminder
// go off again for everyone every five minutes.
func TestListReminder_OneBrokenPhoneDoesNotRepeatItForEveryone(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-broken@example.com", "Password123!")
	ben := createTestUser(t, "ben-broken@example.com", "Password123!")
	listID := listDueAgo(t, time.Minute, ana.ID, ben.ID)
	push := &flakyPush{failFor: map[uuid.UUID]bool{ben.ID: true}, sent: map[uuid.UUID]int{}}

	runListReminder(push)
	_, err := testDB.Exec(context.Background(), `UPDATE lists SET reminder_claimed_at = now() - interval '6 minutes' WHERE id = $1`, listID)
	require.NoError(t, err)
	runListReminder(push)

	require.Equal(t, 1, push.sent[ana.ID], "Ana is reminded once")
	require.False(t, listReminderPending(t, listID))
}

// When nobody's phone takes the push it is tried again, for a while, then
// left to the inbox.
func TestListReminder_UndeliverablePushIsRetriedThenLeftToTheInbox(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-alone@example.com", "Password123!")
	push := &flakyPush{failFor: map[uuid.UUID]bool{ana.ID: true}, sent: map[uuid.UUID]int{}}

	fresh := listDueAgo(t, time.Minute, ana.ID)
	runListReminder(push)
	require.True(t, listReminderPending(t, fresh), "a just-due reminder is tried again")

	clearTables(t)
	ana = createTestUser(t, "ana-alone@example.com", "Password123!")
	push.failFor = map[uuid.UUID]bool{ana.ID: true}
	stale := listDueAgo(t, 40*time.Minute, ana.ID)
	runListReminder(push)
	require.False(t, listReminderPending(t, stale), "not tried every five minutes forever")
}

// Trying a reminder again does not bring back an inbox entry already read.
func TestListReminder_RetryKeepsTheInboxEntryRead(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-retry@example.com", "Password123!")
	listID := listDueAgo(t, time.Minute, ana.ID)
	push := &flakyPush{failFor: map[uuid.UUID]bool{ana.ID: true}, sent: map[uuid.UUID]int{}}

	runListReminder(push)
	_, err := testDB.Exec(context.Background(), `UPDATE notifications SET is_read = true, read_at = now() WHERE user_id = $1`, ana.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(context.Background(), `UPDATE lists SET reminder_claimed_at = now() - interval '6 minutes' WHERE id = $1`, listID)
	require.NoError(t, err)
	runListReminder(push)

	var unread int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT count(*) FROM notifications WHERE user_id = $1 AND NOT is_read`, ana.ID).Scan(&unread))
	require.Equal(t, 0, unread)
}

// A chore reminder whose push no phone takes is in the inbox; it is not
// pushed again every morning the turn stays open.
func TestChoreReminder_UndeliverablePushIsLeftToTheInbox(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "broken-chore@example.com", "Password123!")
	tok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, tok, "Broken House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, tok, gid, admin.ID)
	householdAtNine(t, gid)
	push := &flakyPush{failFor: map[uuid.UUID]bool{admin.ID: true}, sent: map[uuid.UUID]int{}}

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), push)
	jobs.NewChoreReminderWithDispatcher(testDB, notif, logger.New("test")).Run()

	var reminded bool
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT reminder_sent_at IS NOT NULL FROM chore_assignments WHERE chore_id = $1 AND status = 'pending'`, choreID).Scan(&reminded))
	require.True(t, reminded)
	require.Equal(t, 1, householdNotifications(t, admin.ID, gid))
}

// A housemate with no phone does not make a push outage look delivered: the
// reminder is tried again for the one who has a phone.
func TestListReminder_HousemateWithoutAPhoneDoesNotCountAsReached(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-outage@example.com", "Password123!")
	ben := createTestUser(t, "ben-nophone@example.com", "Password123!")
	listID := listDueAgo(t, time.Minute, ana.ID, ben.ID)
	push := &flakyPush{failFor: map[uuid.UUID]bool{ana.ID: true}, noDevice: map[uuid.UUID]bool{ben.ID: true}, sent: map[uuid.UUID]int{}}

	runListReminder(push)

	require.True(t, listReminderPending(t, listID), "nobody was reached: tried again")
}

// With two servers, a reminder the other one claimed while this one was
// still working through its batch goes out once.
func TestListReminder_ClaimTakenOverMidBatchIsSentOnce(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-batch@example.com", "Password123!")
	first := listDueAgo(t, 2*time.Minute, ana.ID)
	var groupID uuid.UUID
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT group_id FROM lists WHERE id = $1`, first).Scan(&groupID))
	second := &models.List{ID: uuid.New(), GroupID: groupID, Name: "Hardware", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), second))
	_, err := testDB.Exec(context.Background(), `UPDATE lists SET remind_at = now() - interval '1 minute' WHERE id = $1`, second.ID)
	require.NoError(t, err)

	nodeB := &reminderHook{}
	nodeA := &reminderHook{during: func() {
		// Node A is slow: its lease on the rest of the batch runs out and
		// node B claims the second list.
		_, err := testDB.Exec(context.Background(), `UPDATE lists SET reminder_claimed_at = now() - interval '6 minutes' WHERE id = $1`, second.ID)
		require.NoError(t, err)
		jobs.NewListReminderWithDispatcher(testDB, nodeB, logger.New("test")).Run()
	}}
	jobs.NewListReminderWithDispatcher(testDB, nodeA, logger.New("test")).Run()

	require.Equal(t, 1, nodeB.sent, "node B sent the second list")
	require.Equal(t, 1, nodeA.sent, "node A did not send it again")
}

// A timed turn first reminded after its time (due 07:00, the due-soon
// reminder off) says overdue, as the app shows it.
func TestChoreReminder_TurnPastItsTimeSaysOverdue(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "early-admin@example.com", "Password123!")
	tok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, tok, "Early House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, tok, gid, admin.ID)
	householdAtNine(t, gid)
	_, err := testDB.Exec(context.Background(),
		`UPDATE chore_assignments SET due_date = now() - interval '2 hours' WHERE chore_id = $1 AND status = 'pending'`, choreID)
	require.NoError(t, err)

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	jobs.NewChoreReminderWithDispatcher(testDB, notif, logger.New("test")).Run()

	var title string
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT title FROM notifications WHERE user_id = $1 AND group_id = $2`, admin.ID, gid).Scan(&title))
	require.Equal(t, "Chore overdue", title)
}

// A list reminder set again (to a moment already come) while the old one
// is going out, and claimed by the next run, is not marked sent by the old
// send.
func TestListReminder_ResetToNowDuringItsSendIsNotLost(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-reset@example.com", "Password123!")
	listID := listDueAgo(t, time.Minute, ana.ID)

	reminders := &reminderHook{during: func() {
		// SetListReminder, then the next run's claim.
		_, err := testDB.Exec(context.Background(), `
			UPDATE lists SET remind_at = now() - interval '1 second', reminder_sent_at = NULL,
				reminder_claimed_at = now() + interval '1 second'
			WHERE id = $1`, listID)
		require.NoError(t, err)
	}}
	jobs.NewListReminderWithDispatcher(testDB, reminders, logger.New("test")).Run()

	require.True(t, listReminderPending(t, listID), "the next run sends the new one")
}

// A reminder whose time passed while its list was archived does not go off
// when the list is restored.
func TestListReminder_PassedWhileArchivedStaysQuietOnRestore(t *testing.T) {
	clearTables(t)
	ana := createTestUser(t, "ana-restore@example.com", "Password123!")
	listID := listDueAgo(t, time.Hour, ana.ID)
	_, err := testDB.Exec(context.Background(), `UPDATE lists SET archived_at = now() - interval '2 hours' WHERE id = $1`, listID)
	require.NoError(t, err)

	require.NoError(t, newTestListRepo().SetListArchived(context.Background(), listID, ana.ID, false))
	reminders := &reminderHook{}
	jobs.NewListReminderWithDispatcher(testDB, reminders, logger.New("test")).Run()

	require.Zero(t, reminders.sent, "no reminder for a time that passed while archived")
}

// A paused chore keeps its pending turn, but nobody is reminded of it: the
// household stopped the chore.
func TestChoreReminder_PausedChoreIsNotReminded(t *testing.T) {
	clearTables(t)
	router, _ := newGroupRouter(t)
	choreRouter, _ := newChoreRouter(t)
	admin := createTestUser(t, "paused-remind@example.com", "Password123!")
	tok := generateTestToken(admin.ID)
	gid := createGroupViaAPI(t, router, tok, "Paused House")
	choreID, _ := choreTurnHeldBy(t, choreRouter, tok, gid, admin.ID)
	householdAtNine(t, gid)

	rec := execRequest(t, choreRouter, "PATCH", "/api/v1/chores/"+choreID.String(), map[string]any{"is_active": false}, tok)
	requireStatus(t, rec, http.StatusOK)
	reminders := &reminderCounter{}
	jobs.NewChoreReminderWithDispatcher(testDB, reminders, logger.New("test")).Run()

	require.Zero(t, reminders.sent, "a paused chore's turn was reminded")
}
