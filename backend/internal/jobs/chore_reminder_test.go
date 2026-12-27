package jobs

import (
	"context"
	"encoding/json"
	"fmt"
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
	listErr error
}

func newFakeChoreTurns(turns ...choreTurn) *fakeChoreTurns {
	return &fakeChoreTurns{turns: turns, claimed: map[uuid.UUID]bool{}, sent: map[uuid.UUID]bool{}, taken: map[uuid.UUID]bool{}, prefs: map[uuid.UUID]*models.NotificationPreference{}}
}

func (f *fakeChoreTurns) ListUnremindedTurns(_ context.Context, cutoff time.Time) ([]choreTurn, error) {
	if f.listErr != nil {
		return nil, f.listErr
	}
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
	// Stored at their day's midnight, so due all day ("log when done"); a
	// timed turn due before the morning would be overdue by then.
	for _, turn := range []*choreTurn{&bins, &dishes, &tomorrow, &plants} {
		turn.DayOnly = true
	}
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

// A turn whose day passed without a reminder (handed on from someone who
// left, reassigned while late) is named once the next morning and says it
// is overdue, not due today; with other chores that morning it is one of
// the list.
func TestChoreReminder_LateTurnSaysOverdue(t *testing.T) {
	const zone = "Europe/Berlin"
	user := uuid.New()
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(user, uuid.New(), "Bins", today.AddDate(0, 0, -1), zone))
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(10 * time.Hour))

	require.Len(t, inbox.sent, 1)
	assert.Equal(t, "Chore overdue", inbox.sent[0].title)
	assert.Equal(t, "Bins is overdue", inbox.sent[0].body)
	assert.Equal(t, models.NotificationTemplateChoreOverdue, inbox.sent[0].payload.Copy.Template)

	group := uuid.New()
	store = newFakeChoreTurns(
		turnDue(user, group, "Bins", today.AddDate(0, 0, -1), zone),
		turnDue(user, group, "Dishes", today, zone),
	)
	inbox = &reminderInbox{}
	job = &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(10 * time.Hour))

	require.Len(t, inbox.sent, 1)
	assert.Equal(t, models.NotificationTemplateChoresToday, inbox.sent[0].payload.Copy.Template)
	assert.Equal(t, "Bins, Dishes", inbox.sent[0].body)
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

// "Due today" ends at the household's midnight: at 20:00 in Kolkata a turn
// due at 01:00 the next local day is tomorrow's, though it is still the same
// UTC day.
func TestDueBeforeTomorrow_HouseholdCalendar(t *testing.T) {
	kolkata, _ := time.LoadLocation("Asia/Kolkata")
	now := time.Date(2027, time.January, 10, 20, 0, 0, 0, kolkata)
	assert.False(t, dueBeforeTomorrow(time.Date(2027, time.January, 11, 1, 0, 0, 0, kolkata), now))
	assert.True(t, dueBeforeTomorrow(time.Date(2027, time.January, 10, 23, 0, 0, 0, kolkata), now))
}

func TestChoreReminder_ListErrorSendsNothing(t *testing.T) {
	const zone = "UTC"
	today := householdDay(zone, 2027, time.March, 3)
	store := newFakeChoreTurns(turnDue(uuid.New(), uuid.New(), "Bins", today, zone))
	store.listErr = assert.AnError
	pusher := new(mockPusher)
	job := newChoreReminder(store, pusher, logger.New("test"))

	job.RunAt(today.Add(9 * time.Hour))

	pusher.AssertNotCalled(t, "SendToUser")
	assert.Empty(t, store.claimed)
}

// countingPusher counts the pushes each person got.
type countingPusher struct {
	sent map[uuid.UUID]int
}

func (p *countingPusher) SendToUser(userID uuid.UUID, _ string) error {
	if p.sent == nil {
		p.sent = map[uuid.UUID]int{}
	}
	p.sent[userID]++
	return nil
}

func (p *countingPusher) BroadcastToGroup(uuid.UUID, string) error { return nil }

func (p *countingPusher) BroadcastToGroupExcluding(uuid.UUID, uuid.UUID, string) error {
	return nil
}

// A chore reminder goes out at 09:00 in each household's own time zone, and
// once: on a January Monday 08:00 UTC is 09:00 in Berlin, 09:00 UTC is 09:00
// in London and 17:00 UTC is 09:00 in Los Angeles. The job runs every half
// hour through the UTC day; later runs that morning send nothing more.
func TestChoreReminder_AtNineInEachHousehold(t *testing.T) {
	wantHour := map[string]int{"Europe/Berlin": 8, "Europe/London": 9, "America/Los_Angeles": 17}
	store := newFakeChoreTurns()
	zoneOf := map[uuid.UUID]string{}
	for zone := range wantHour {
		user := uuid.New()
		zoneOf[user] = zone
		evening := householdDay(zone, 2027, time.January, 11).Add(20 * time.Hour)
		store.turns = append(store.turns, turnDue(user, uuid.New(), "Bins", evening, zone))
	}
	pusher := &countingPusher{}
	job := newChoreReminder(store, pusher, logger.New("test"))

	firstHour := map[string]int{}
	for hour := 0; hour < 24; hour++ {
		for _, minute := range []int{0, 30} {
			job.RunAt(time.Date(2027, time.January, 11, hour, minute, 0, 0, time.UTC))
			for user := range pusher.sent {
				if _, ok := firstHour[zoneOf[user]]; !ok {
					firstHour[zoneOf[user]] = hour
				}
			}
		}
	}

	assert.Equal(t, wantHour, firstHour)
	for user, n := range pusher.sent {
		assert.Equal(t, 1, n, "%s is reminded once", zoneOf[user])
	}
}

// titlePusher keeps the title of every push, in order.
type titlePusher struct {
	titles []string
}

func (p *titlePusher) SendToUser(_ uuid.UUID, payload string) error {
	var push pushPayload
	if err := json.Unmarshal([]byte(payload), &push); err != nil {
		return err
	}
	p.titles = append(p.titles, push.Title)
	return nil
}

func (p *titlePusher) BroadcastToGroup(uuid.UUID, string) error { return nil }

func (p *titlePusher) BroadcastToGroupExcluding(uuid.UUID, uuid.UUID, string) error {
	return nil
}

// remindedTitles runs the job each morning at 09:00 household time and
// returns each push as "<label>: <title>".
func remindedTitles(t *testing.T, turn choreTurn, pref func(*models.NotificationPreference), mornings []string, at []time.Time) []string {
	t.Helper()
	store := newFakeChoreTurns(turn)
	if pref != nil {
		p := models.DefaultNotificationPreference(turn.UserID, turn.GroupID)
		pref(p)
		store.prefs[turn.UserID] = p
	}
	pusher := &titlePusher{}
	job := newChoreReminder(store, pusher, logger.New("test"))
	var got []string
	for i, morning := range at {
		before := len(pusher.titles)
		job.RunAt(morning)
		for _, title := range pusher.titles[before:] {
			got = append(got, mornings[i]+": "+title)
		}
	}
	return got
}

// A turn gets one reminder, on the morning of its day (the day-of
// preference): there is no day-before push (plans/067). A "log when done"
// turn is due all its day, stored as that day's midnight, so it is reminded
// on its day as due today. A timed turn due before that morning's 09:00 is
// already past its time when reminded, so it says overdue, as the app shows
// it. With the day-of preference off nothing is pushed.
func TestChoreReminder_RemindsOnTheTurnsDay(t *testing.T) {
	berlin, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	dayBefore := time.Date(2027, time.January, 10, 9, 0, 0, 0, berlin)
	day := dayBefore.AddDate(0, 0, 1)
	midnight := time.Date(2027, time.January, 11, 0, 0, 0, 0, berlin)
	early := time.Date(2027, time.January, 11, 3, 0, 0, 0, berlin)
	noSoon := func(p *models.NotificationPreference) { p.ChoreDue = false }
	noToday := func(p *models.NotificationPreference) { p.ChoreDueDayOf = false }
	for _, tc := range []struct {
		name    string
		due     time.Time
		dayOnly bool
		pref    func(*models.NotificationPreference)
		want    []string
	}{
		{"day-only turn", midnight, true, nil, []string{"day: Chore due today"}},
		{"day-only turn, due soon off", midnight, true, noSoon, []string{"day: Chore due today"}},
		{"day-only turn, day-of off", midnight, true, noToday, nil},
		{"timed turn early in its day", early, false, nil, []string{"day: Chore overdue"}},
		{"timed turn early in its day, due soon off", early, false, noSoon, []string{"day: Chore overdue"}},
		{"timed turn early in its day, day-of off", early, false, noToday, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			turn := turnDue(uuid.New(), uuid.New(), "Dishes", tc.due, "Europe/Berlin")
			turn.DayOnly = tc.dayOnly
			got := remindedTitles(t, turn, tc.pref,
				[]string{"day before", "day", "day after"}, []time.Time{dayBefore, day, day.AddDate(0, 0, 1)})
			assert.Equal(t, tc.want, got)
		})
	}
}

// On the weekends the clocks change, a turn is still reminded on its own
// day: one due Sunday 09:30 after the spring change says due today, one due
// Sunday 08:30 after the autumn change (before that morning's 09:00) says
// overdue, and neither is pushed on the Saturday.
func TestChoreReminder_OnItsDayAcrossAClockChange(t *testing.T) {
	berlin, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name     string
		saturday time.Time
		due      time.Time
		want     []string
	}{
		{"spring", time.Date(2027, time.March, 27, 9, 0, 0, 0, berlin),
			time.Date(2027, time.March, 28, 9, 30, 0, 0, berlin), []string{"sunday: Chore due today"}},
		{"autumn", time.Date(2027, time.October, 30, 9, 0, 0, 0, berlin),
			time.Date(2027, time.October, 31, 8, 30, 0, 0, berlin), []string{"sunday: Chore overdue"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			turn := turnDue(uuid.New(), uuid.New(), "Dishes", tc.due, "Europe/Berlin")
			got := remindedTitles(t, turn, nil,
				[]string{"saturday", "sunday"}, []time.Time{tc.saturday, tc.saturday.AddDate(0, 0, 1)})
			assert.Equal(t, tc.want, got)
		})
	}
}

// undeliverableInbox saves the inbox entry but reaches no phone.
type undeliverableInbox struct{ reminderInbox }

func (d *undeliverableInbox) DispatchToUsers(ctx context.Context, users []uuid.UUID, group uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	_ = d.reminderInbox.DispatchToUsers(ctx, users, group, nType, title, body, payload)
	return fmt.Errorf("dispatch: %w", models.ErrPushUndelivered)
}

// A reminder whose push no phone takes is in the inbox; it is settled, not
// pushed again every morning the turn stays open.
func TestChoreReminder_UndeliverablePushIsSettled(t *testing.T) {
	const zone = "UTC"
	today := householdDay(zone, 2027, time.March, 3)
	turn := turnDue(uuid.New(), uuid.New(), "Bins", today, zone)
	store := newFakeChoreTurns(turn)
	inbox := &undeliverableInbox{}
	job := &ChoreReminder{repo: store, dispatcher: inbox, log: logger.New("test")}

	job.RunAt(today.Add(9 * time.Hour))

	assert.Len(t, inbox.sent, 1)
	assert.True(t, store.sent[turn.AssignmentID])
}

// An area shared by two is one turn: both hear of it, once.
func TestChoreReminder_AnAreaIsToldToBothWhoShareIt(t *testing.T) {
	const zone = "Europe/Berlin"
	group, jo, sam := uuid.New(), uuid.New(), uuid.New()
	today := householdDay(zone, 2027, time.March, 1)
	kitchen := turnDue(jo, group, "Kitchen", today.AddDate(0, 0, 6), zone)
	kitchen.Area = true
	shared := kitchen
	shared.UserID = sam
	store := newFakeChoreTurns(turnDue(jo, group, "Bins", today.Add(12*time.Hour), zone), kitchen, shared)
	inbox := &reminderInbox{}
	job := &ChoreReminder{repo: everyTurn{store}, dispatcher: inbox, log: logger.New("test")}
	job.RunAt(today.Add(9 * time.Hour))
	job.RunAt(today.Add(10 * time.Hour))

	require.Len(t, inbox.sent, 2)
	said := map[uuid.UUID]string{}
	for _, s := range inbox.sent {
		said[s.users[0]] = s.body
	}
	assert.Equal(t, "Bins. Yours from today: Kitchen", said[jo])
	assert.Equal(t, "Yours from today: Kitchen", said[sam])
}

// everyTurn has the areas too, which the store picks by the day their week
// begins.
type everyTurn struct{ *fakeChoreTurns }

func (f everyTurn) ListUnremindedTurns(ctx context.Context, _ time.Time) ([]choreTurn, error) {
	return f.fakeChoreTurns.ListUnremindedTurns(ctx, time.Now().AddDate(10, 0, 0))
}
