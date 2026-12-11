package jobs

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"
)

// fakeChoreTurns is the reminder's store: the pending turns, who claimed
// which, and which were marked reminded.
type fakeChoreTurns struct {
	turns   []choreTurn
	claimed map[uuid.UUID]bool
	sent    map[uuid.UUID]bool
	taken   map[uuid.UUID]bool // held by another replica
	prefs   map[uuid.UUID]*models.NotificationPreference
}

func newFakeChoreTurns(turns ...choreTurn) *fakeChoreTurns {
	return &fakeChoreTurns{turns: turns, claimed: map[uuid.UUID]bool{}, sent: map[uuid.UUID]bool{}, taken: map[uuid.UUID]bool{}, prefs: map[uuid.UUID]*models.NotificationPreference{}}
}

func (f *fakeChoreTurns) ListUnremindedTurns(_ context.Context, cutoff time.Time) ([]choreTurn, error) {
	var out []choreTurn
	for _, t := range f.turns {
		if !f.sent[t.AssignmentID] && !t.DueDate.After(cutoff) {
			out = append(out, t)
		}
	}
	return out, nil
}

func (f *fakeChoreTurns) ClaimTurns(_ context.Context, ids []uuid.UUID) ([]uuid.UUID, error) {
	var won []uuid.UUID
	for _, id := range ids {
		if f.taken[id] || f.sent[id] {
			continue
		}
		f.claimed[id] = true
		won = append(won, id)
	}
	return won, nil
}

func (f *fakeChoreTurns) MarkRemindersSent(_ context.Context, ids []uuid.UUID, _ time.Time) error {
	for _, id := range ids {
		f.sent[id] = true
	}
	return nil
}

func (f *fakeChoreTurns) GetUserPreference(_ context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	if p, ok := f.prefs[userID]; ok {
		return p, nil
	}
	return models.DefaultNotificationPreference(userID, groupID), nil
}

type sentReminder struct {
	users   []uuid.UUID
	nType   string
	title   string
	body    string
	payload models.NotificationPayload
}

type reminderInbox struct{ sent []sentReminder }

func (d *reminderInbox) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

func (d *reminderInbox) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	d.sent = append(d.sent, sentReminder{users, nType, title, body, payload})
	return nil
}

func turnDue(user, group uuid.UUID, name string, due time.Time, zone string) choreTurn {
	return choreTurn{AssignmentID: uuid.New(), ChoreID: uuid.New(), UserID: user, GroupID: group, ChoreName: name, DueDate: due, TimeZone: zone}
}

// A household's day starts at its own midnight; turns are stored there.
func householdDay(zone string, y int, m time.Month, d int) time.Time {
	loc, _ := time.LoadLocation(zone)
	return time.Date(y, m, d, 0, 0, 0, 0, loc)
}

func TestChoreReminder_OneMorningPushPerPersonListingTheirChores(t *testing.T) {
	const zone = "Europe/Berlin"
	group, jo, sam := uuid.New(), uuid.New(), uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	bins := turnDue(jo, group, "Bins", today, zone)
	dishes := turnDue(jo, group, "Dishes", today, zone)
	tomorrow := turnDue(jo, group, "Hoover", today.AddDate(0, 0, 1), zone)
	plants := turnDue(sam, group, "Plants", today, zone)
	store := newFakeChoreTurns(bins, dishes, tomorrow, plants)
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(9*time.Hour + 5*time.Minute))

	require.Len(t, inbox.sent, 2, "one push for Jo, one for Sam")
	byUser := map[uuid.UUID]sentReminder{}
	for _, s := range inbox.sent {
		require.Len(t, s.users, 1)
		byUser[s.users[0]] = s
	}
	joPush := byUser[jo]
	assert.Equal(t, models.NotificationTypeChoreDueDayOf, joPush.nType)
	assert.Equal(t, "Bins, Dishes", joPush.body)
	require.NotNil(t, joPush.payload.Copy)
	assert.Equal(t, models.NotificationTemplateChoresToday, joPush.payload.Copy.Template)
	assert.Equal(t, "2", joPush.payload.Copy.Params["chore_count"])
	samPush := byUser[sam]
	assert.Equal(t, "Plants is due today", samPush.body)
	assert.Equal(t, models.NotificationTemplateChoreDueToday, samPush.payload.Copy.Template)
	assert.True(t, store.sent[bins.AssignmentID] && store.sent[dishes.AssignmentID] && store.sent[plants.AssignmentID])
	assert.False(t, store.sent[tomorrow.AssignmentID], "tomorrow's turn waits for tomorrow morning")
}

// 09:00 on the server's clock is 04:00 in New York: the household hears
// nothing until its own morning.
func TestChoreReminder_WaitsForTheHouseholdsMorning(t *testing.T) {
	const zone = "America/New_York"
	group, jo := uuid.New(), uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	bins := turnDue(jo, group, "Bins", today, zone)
	store := newFakeChoreTurns(bins)
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(time.Date(2027, time.March, 3, 9, 0, 0, 0, time.UTC))
	assert.Empty(t, inbox.sent, "04:00 in New York")
	assert.False(t, store.claimed[bins.AssignmentID], "nothing is claimed before the morning")

	job.RunAt(time.Date(2027, time.March, 3, 14, 0, 0, 0, time.UTC))
	require.Len(t, inbox.sent, 1, "09:00 in New York")
}

// A turn added in the afternoon is on Home; it is not pushed.
func TestChoreReminder_NothingAfterTheMorning(t *testing.T) {
	const zone = "Europe/Berlin"
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(uuid.New(), uuid.New(), "Bins", today, zone))
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(15 * time.Hour))

	assert.Empty(t, inbox.sent)
}

// A turn whose day passed without a reminder is named once the next
// morning, with the list copy (it is no longer "due today").
func TestChoreReminder_LateTurnUsesTheListCopy(t *testing.T) {
	const zone = "Europe/Berlin"
	user := uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(user, uuid.New(), "Bins", today.AddDate(0, 0, -1), zone))
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(10 * time.Hour))

	require.Len(t, inbox.sent, 1)
	assert.Equal(t, models.NotificationTemplateChoresToday, inbox.sent[0].payload.Copy.Template)
	assert.Equal(t, "1", inbox.sent[0].payload.Copy.Params["chore_count"])
}

func TestChoreReminder_RemindsOnce(t *testing.T) {
	const zone = "Europe/Berlin"
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(uuid.New(), uuid.New(), "Bins", today, zone))
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(9 * time.Hour))
	job.RunAt(today.Add(10 * time.Hour))
	job.RunAt(today.Add(11 * time.Hour))

	assert.Len(t, inbox.sent, 1)
}

func TestChoreReminder_SkipsTurnsAnotherReplicaHolds(t *testing.T) {
	const zone = "UTC"
	today := householdDay(zone, 2027, time.March, 3)
	turn := turnDue(uuid.New(), uuid.New(), "Bins", today, zone)
	store := newFakeChoreTurns(turn)
	store.taken[turn.AssignmentID] = true
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(9 * time.Hour))

	assert.Empty(t, inbox.sent)
}

func TestChoreReminder_RespectsDueTodayOptOut(t *testing.T) {
	const zone = "UTC"
	user := uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	turn := turnDue(user, uuid.New(), "Bins", today, zone)
	store := newFakeChoreTurns(turn)
	store.prefs[user] = &models.NotificationPreference{UserID: user, ChoreDue: true, ChoreDueDayOf: false, PushEnabled: true}
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(9 * time.Hour))

	assert.Empty(t, inbox.sent)
	assert.True(t, store.sent[turn.AssignmentID], "an opted-out turn is settled, not retried")
}

type mockPusher struct {
	mock.Mock
}

func (m *mockPusher) SendToUser(userID uuid.UUID, payload string) error {
	args := m.Called(userID, payload)
	return args.Error(0)
}

func (m *mockPusher) BroadcastToGroup(groupID uuid.UUID, payload string) error {
	args := m.Called(groupID, payload)
	return args.Error(0)
}

func (m *mockPusher) BroadcastToGroupExcluding(groupID, excludeUserID uuid.UUID, payload string) error {
	args := m.Called(groupID, excludeUserID, payload)
	return args.Error(0)
}

func TestChoreReminder_PushFallbackRespectsPushDisabled(t *testing.T) {
	const zone = "UTC"
	user := uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(user, uuid.New(), "Bins", today, zone))
	store.prefs[user] = &models.NotificationPreference{UserID: user, ChoreDueDayOf: true, PushEnabled: false}
	pusher := new(mockPusher)
	job := newChoreReminder(store, pusher, logger.New("test"))

	job.RunAt(today.Add(9 * time.Hour))

	pusher.AssertNotCalled(t, "SendToUser")
}

func TestChoreReminder_PushFallbackSends(t *testing.T) {
	const zone = "UTC"
	user := uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(user, uuid.New(), "Bins", today, zone))
	pusher := new(mockPusher)
	pusher.On("SendToUser", user, mock.AnythingOfType("string")).Return(nil)
	job := newChoreReminder(store, pusher, logger.New("test"))

	job.RunAt(today.Add(9 * time.Hour))

	pusher.AssertExpectations(t)
}

func pointerToTime(value time.Time) *time.Time { return &value }

// "Due today" ends at the household's midnight: at 20:00 in Kolkata a turn
// due at 01:00 the next local day is tomorrow's, though it is still the same
// UTC day.
func TestDueBeforeTomorrow_HouseholdCalendar(t *testing.T) {
	kolkata, _ := time.LoadLocation("Asia/Kolkata")
	now := time.Date(2027, time.January, 10, 20, 0, 0, 0, kolkata)
	assert.False(t, dueBeforeTomorrow(time.Date(2027, time.January, 11, 1, 0, 0, 0, kolkata), now))
	assert.True(t, dueBeforeTomorrow(time.Date(2027, time.January, 10, 23, 0, 0, 0, kolkata), now))
}
