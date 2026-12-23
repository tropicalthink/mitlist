package jobs

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"
)

type mockWeeklySummaryRepo struct {
	mock.Mock
	// story is the week WeekStory answers; a week with a chore done when nil.
	story *models.WeekStory
}

func (m *mockWeeklySummaryRepo) WeekStory(context.Context, uuid.UUID, time.Time, string) (models.WeekStory, error) {
	if m.story != nil {
		return *m.story, nil
	}
	return models.WeekStory{ChoresDone: 1}, nil
}

func (m *mockWeeklySummaryRepo) ListWeeklyActivity(ctx context.Context, since time.Time) ([]groupActivity, error) {
	args := m.Called(ctx, since)
	return args.Get(0).([]groupActivity), args.Error(1)
}

func (m *mockWeeklySummaryRepo) ListGroupMembers(ctx context.Context, groupID uuid.UUID) ([]uuid.UUID, error) {
	args := m.Called(ctx, groupID)
	return args.Get(0).([]uuid.UUID), args.Error(1)
}

func (m *mockWeeklySummaryRepo) GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	args := m.Called(ctx, userID, groupID)
	if p := args.Get(0); p != nil {
		return p.(*models.NotificationPreference), args.Error(1)
	}
	return nil, args.Error(1)
}

func TestWeeklySummary_Run(t *testing.T) {
	log := logger.New("test")
	repo := new(mockWeeklySummaryRepo)
	pusher := new(mockPusher)

	groupID := uuid.New()
	userID := uuid.New()

	repo.On("ListWeeklyActivity", mock.Anything, mock.AnythingOfType("time.Time")).Return([]groupActivity{
		{GroupID: groupID, Count: 5},
	}, nil)
	repo.On("ListGroupMembers", mock.Anything, groupID).Return([]uuid.UUID{userID}, nil)
	repo.On("GetUserPreference", mock.Anything, userID, groupID).Return(&models.NotificationPreference{
		UserID:       userID,
		GroupID:      groupID,
		WeeklyDigest: true,
		PushEnabled:  true,
	}, nil)
	pusher.On("SendToUser", userID, mock.AnythingOfType("string")).Return(nil)

	summary := newWeeklySummary(repo, pusher, log)
	summary.RunAt(mondayNineUTC)

	repo.AssertExpectations(t)
	pusher.AssertExpectations(t)
}

// weeklySummaryRepoWithLedger knows which households already had their digest.
type weeklySummaryRepoWithLedger struct {
	*mockWeeklySummaryRepo
	sent map[uuid.UUID]bool
}

func (r weeklySummaryRepoWithLedger) HouseholdsSentSince(context.Context, time.Time) (map[uuid.UUID]bool, error) {
	return r.sent, nil
}

// With two API nodes, one can claim the job right after the other finished
// it (clock drift, a slow tick, a restart at 09:00), or after the other died
// partway: households that had their summary do not get it twice, and the
// ones still waiting get theirs.
func TestWeeklySummary_Run_SendsOnlyToHouseholdsNotYetSent(t *testing.T) {
	repo := new(mockWeeklySummaryRepo)
	pusher := new(mockPusher)
	doneGroup, doneUser := uuid.New(), uuid.New()
	waitingGroup, waitingUser := uuid.New(), uuid.New()
	repo.On("ListWeeklyActivity", mock.Anything, mock.AnythingOfType("time.Time")).Return([]groupActivity{
		{GroupID: doneGroup, Count: 5},
		{GroupID: waitingGroup, Count: 2},
	}, nil)
	for group, user := range map[uuid.UUID]uuid.UUID{doneGroup: doneUser, waitingGroup: waitingUser} {
		repo.On("ListGroupMembers", mock.Anything, group).Return([]uuid.UUID{user}, nil).Maybe()
		repo.On("GetUserPreference", mock.Anything, user, group).Return(&models.NotificationPreference{
			UserID: user, GroupID: group, WeeklyDigest: true, PushEnabled: true,
		}, nil).Maybe()
		pusher.On("SendToUser", user, mock.AnythingOfType("string")).Return(nil).Maybe()
	}

	summary := newWeeklySummary(weeklySummaryRepoWithLedger{repo, map[uuid.UUID]bool{doneGroup: true}}, pusher, logger.New("test"))
	summary.RunAt(mondayNineUTC)

	pusher.AssertNotCalled(t, "SendToUser", doneUser, mock.AnythingOfType("string"))
	pusher.AssertCalled(t, "SendToUser", waitingUser, mock.AnythingOfType("string"))
}

func TestWeeklySummaryRepoHouseholdsSentSince(t *testing.T) {
	pool, err := pgxmock.NewPool()
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	since := time.Date(2026, 12, 13, 9, 0, 0, 0, time.UTC)
	groupID := uuid.New()
	pool.ExpectQuery(`SELECT DISTINCT group_id FROM notifications WHERE type = \$1 AND created_at >= \$2 AND group_id IS NOT NULL`).
		WithArgs(models.NotificationTypeWeeklyDigest, since).
		WillReturnRows(pgxmock.NewRows([]string{"group_id"}).AddRow(groupID))

	sent, err := (&weeklySummaryRepoImpl{db: pool}).HouseholdsSentSince(context.Background(), since)
	require.NoError(t, err)
	require.Equal(t, map[uuid.UUID]bool{groupID: true}, sent)
	require.NoError(t, pool.ExpectationsWereMet())
}

func TestWeeklySummary_Run_ListError(t *testing.T) {
	log := logger.New("test")
	repo := new(mockWeeklySummaryRepo)
	pusher := new(mockPusher)

	repo.On("ListWeeklyActivity", mock.Anything, mock.AnythingOfType("time.Time")).Return([]groupActivity{}, assert.AnError)

	summary := newWeeklySummary(repo, pusher, log)
	summary.RunAt(mondayNineUTC)

	repo.AssertExpectations(t)
	pusher.AssertNotCalled(t, "SendToUser")
}

func TestWeeklySummary_Run_RespectsWeeklyDigestOptOut(t *testing.T) {
	log := logger.New("test")
	repo := new(mockWeeklySummaryRepo)
	pusher := new(mockPusher)

	groupID := uuid.New()
	userID := uuid.New()

	repo.On("ListWeeklyActivity", mock.Anything, mock.AnythingOfType("time.Time")).Return([]groupActivity{
		{GroupID: groupID, Count: 3},
	}, nil)
	repo.On("ListGroupMembers", mock.Anything, groupID).Return([]uuid.UUID{userID}, nil)
	repo.On("GetUserPreference", mock.Anything, userID, groupID).Return(&models.NotificationPreference{
		UserID:       userID,
		GroupID:      groupID,
		WeeklyDigest: false,
		PushEnabled:  true,
	}, nil)

	summary := newWeeklySummary(repo, pusher, log)
	summary.RunAt(mondayNineUTC)

	repo.AssertExpectations(t)
	pusher.AssertNotCalled(t, "SendToUser")
}

func TestWeeklySummary_Run_RespectsPushDisabled(t *testing.T) {
	log := logger.New("test")
	repo := new(mockWeeklySummaryRepo)
	pusher := new(mockPusher)

	groupID := uuid.New()
	userID := uuid.New()

	repo.On("ListWeeklyActivity", mock.Anything, mock.AnythingOfType("time.Time")).Return([]groupActivity{
		{GroupID: groupID, Count: 7},
	}, nil)
	repo.On("ListGroupMembers", mock.Anything, groupID).Return([]uuid.UUID{userID}, nil)
	repo.On("GetUserPreference", mock.Anything, userID, groupID).Return(&models.NotificationPreference{
		UserID:       userID,
		GroupID:      groupID,
		WeeklyDigest: true,
		PushEnabled:  false,
	}, nil)

	summary := newWeeklySummary(repo, pusher, log)
	summary.RunAt(mondayNineUTC)

	repo.AssertExpectations(t)
	pusher.AssertNotCalled(t, "SendToUser")
}

func TestWeeklySummaryRepoTryClaim(t *testing.T) {
	pool, err := pgxmock.NewPool()
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	pool.ExpectBegin()
	pool.ExpectQuery(`SELECT pg_try_advisory_xact_lock\(\$1\)`).
		WithArgs(weeklySummaryAdvisoryLockKey).
		WillReturnRows(pgxmock.NewRows([]string{"acquired"}).AddRow(true))
	pool.ExpectRollback()

	release, acquired, err := (&weeklySummaryRepoImpl{db: pool}).TryClaim(context.Background())
	require.NoError(t, err)
	require.True(t, acquired)
	require.NoError(t, release())
	require.NoError(t, pool.ExpectationsWereMet())
}

func TestWeeklySummaryRepoTryClaimSkipsAnotherReplica(t *testing.T) {
	pool, err := pgxmock.NewPool()
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	pool.ExpectBegin()
	pool.ExpectQuery(`SELECT pg_try_advisory_xact_lock\(\$1\)`).
		WithArgs(weeklySummaryAdvisoryLockKey).
		WillReturnRows(pgxmock.NewRows([]string{"acquired"}).AddRow(false))
	pool.ExpectRollback()

	_, acquired, err := (&weeklySummaryRepoImpl{db: pool}).TryClaim(context.Background())
	require.NoError(t, err)
	require.False(t, acquired)
	require.NoError(t, pool.ExpectationsWereMet())
}

// 2027-03-01 is a Monday.
var mondayNineUTC = time.Date(2027, time.March, 1, 9, 0, 0, 0, time.UTC)

// Monday 09:00 on the server's clock is 04:00 in New York and 10:00 in
// Berlin: each household gets its summary at nine its own time.
func TestWeeklySummary_ArrivesMondayNineHouseholdTime(t *testing.T) {
	ny, berlin := uuid.New(), uuid.New()
	repo := new(mockWeeklySummaryRepo)
	repo.On("ListWeeklyActivity", mock.Anything, mock.AnythingOfType("time.Time")).Return([]groupActivity{
		{GroupID: ny, Count: 5, TimeZone: "America/New_York"},
		{GroupID: berlin, Count: 7, TimeZone: "Europe/Berlin"},
	}, nil)
	repo.On("ListGroupMembers", mock.Anything, mock.Anything).Return([]uuid.UUID{uuid.New()}, nil)
	inbox := &summaryInbox{}
	summary := &WeeklySummary{repo: repo, dispatcher: inbox, log: logger.New("test")}

	for h := 0; h < 24; h++ {
		inbox.at = time.Date(2027, time.March, 1, h, 0, 0, 0, time.UTC)
		summary.RunAt(inbox.at)
	}

	assert.Equal(t, map[uuid.UUID]int{ny: 14, berlin: 8}, inbox.utcHour, "09:00 New York is 14:00 UTC, 09:00 Berlin is 08:00 UTC")
}

func TestWeeklySummary_QuietOnOtherDays(t *testing.T) {
	repo := new(mockWeeklySummaryRepo)
	summary := &WeeklySummary{repo: repo, dispatcher: &summaryInbox{}, log: logger.New("test")}

	summary.RunAt(time.Date(2027, time.March, 3, 9, 0, 0, 0, time.UTC))

	repo.AssertNotCalled(t, "ListWeeklyActivity", mock.Anything, mock.Anything)
}

type summaryInbox struct {
	utcHour map[uuid.UUID]int
	at      time.Time

	title, body string
	payload     models.NotificationPayload
	sent        int
}

func (d *summaryInbox) DispatchToGroup(_ context.Context, groupID, _ uuid.UUID, _, title, body string, payload models.NotificationPayload) error {
	if d.utcHour == nil {
		d.utcHour = map[uuid.UUID]int{}
	}
	d.utcHour[groupID] = d.at.Hour()
	d.title, d.body, d.payload = title, body, payload
	d.sent++
	return nil
}

// The Monday push says what got done and what is coming, in things, not a
// count of "activities" (plans/067, D-59).
func TestWeeklySummary_SaysWhatGotDoneAndWhatIsAhead(t *testing.T) {
	group := uuid.New()
	repo := &mockWeeklySummaryRepo{story: &models.WeekStory{
		ChoresDone: 6, ItemsBought: 14, MealsHad: 1,
		ChoresAhead: 5, MealsAhead: 4,
		BillsAhead: []models.WeekBill{{Name: "Rent", Due: "2027-03-05"}, {Name: "Internet", Due: "2027-03-01"}},
	}}
	repo.On("ListWeeklyActivity", mock.Anything, mock.Anything).Return([]groupActivity{{GroupID: group, Count: 21, TimeZone: "UTC"}}, nil)
	repo.On("ListGroupMembers", mock.Anything, mock.Anything).Return([]uuid.UUID{uuid.New()}, nil)
	inbox := &summaryInbox{}
	summary := &WeeklySummary{repo: repo, dispatcher: inbox, log: logger.New("test")}

	summary.RunAt(mondayNineUTC)

	assert.Equal(t, "Your week at home", inbox.title)
	assert.Equal(t, "Last week: 6 chores done, 14 things bought, 1 meal on the plan. This week: Rent due Friday, Internet due today, 5 chores due, 4 meals planned.", inbox.body)
	assert.NotContains(t, inbox.body, "activit")
	assert.Equal(t, models.NotificationTemplateWeeklyWeek, inbox.payload.Copy.Template)
	assert.Equal(t, "6", inbox.payload.Copy.Params["chores_done"])
	assert.JSONEq(t, `[{"name":"Rent","due":"2027-03-05"},{"name":"Internet","due":"2027-03-01"}]`, inbox.payload.Copy.Params["bills"])
}

// A week with nothing done and nothing coming sends nothing.
func TestWeeklySummary_AQuietWeekSaysNothing(t *testing.T) {
	repo := &mockWeeklySummaryRepo{story: &models.WeekStory{}}
	repo.On("ListWeeklyActivity", mock.Anything, mock.Anything).Return([]groupActivity{{GroupID: uuid.New(), Count: 2, TimeZone: "UTC"}}, nil)
	inbox := &summaryInbox{}
	summary := &WeeklySummary{repo: repo, dispatcher: inbox, log: logger.New("test")}

	summary.RunAt(mondayNineUTC)

	assert.Zero(t, inbox.sent)
}

func (d *summaryInbox) DispatchToUsers(context.Context, []uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

// weeklyHouseholdsFake has activity in every household and remembers the
// digests it was handed, like the notifications the ledger reads.
type weeklyHouseholdsFake struct {
	groups []groupActivity
	sent   map[uuid.UUID]int
}

func (f *weeklyHouseholdsFake) ListWeeklyActivity(context.Context, time.Time) ([]groupActivity, error) {
	return f.groups, nil
}

func (f *weeklyHouseholdsFake) WeekStory(context.Context, uuid.UUID, time.Time, string) (models.WeekStory, error) {
	return models.WeekStory{ChoresDone: 1}, nil
}

func (f *weeklyHouseholdsFake) ListGroupMembers(context.Context, uuid.UUID) ([]uuid.UUID, error) {
	return nil, nil
}

func (f *weeklyHouseholdsFake) GetUserPreference(_ context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	return models.DefaultNotificationPreference(userID, groupID), nil
}

func (f *weeklyHouseholdsFake) HouseholdsSentSince(context.Context, time.Time) (map[uuid.UUID]bool, error) {
	sent := map[uuid.UUID]bool{}
	for group := range f.sent {
		sent[group] = true
	}
	return sent, nil
}

func (f *weeklyHouseholdsFake) DispatchToGroup(_ context.Context, groupID, _ uuid.UUID, _, _, _ string, _ models.NotificationPayload) error {
	f.sent[groupID]++
	return nil
}

func (f *weeklyHouseholdsFake) DispatchToUsers(context.Context, []uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

// The weekly summary goes out on Monday at 09:00 in each household's own time
// zone, and once. In January: Sunday 19:00 UTC is Monday 09:00 on
// Kiritimati, Monday 08:00 UTC is 09:00 in Berlin, 09:00 UTC in London and
// 17:00 UTC in Los Angeles; Tuesday 09:00 UTC is nobody's Monday.
func TestWeeklySummary_Run_MondayNineInEachHousehold(t *testing.T) {
	zones := []string{"Pacific/Kiritimati", "Europe/Berlin", "Europe/London", "America/Los_Angeles"}
	for _, tc := range []struct {
		at   time.Time
		want string
	}{
		{time.Date(2027, time.January, 10, 19, 0, 0, 0, time.UTC), "Pacific/Kiritimati"},
		{time.Date(2027, time.January, 11, 8, 0, 0, 0, time.UTC), "Europe/Berlin"},
		{time.Date(2027, time.January, 11, 9, 0, 0, 0, time.UTC), "Europe/London"},
		{time.Date(2027, time.January, 11, 17, 0, 0, 0, time.UTC), "America/Los_Angeles"},
		{time.Date(2027, time.January, 12, 9, 0, 0, 0, time.UTC), ""},
	} {
		t.Run(fmt.Sprintf("%s %02d:00 UTC", tc.at.Weekday(), tc.at.Hour()), func(t *testing.T) {
			repo := &weeklyHouseholdsFake{sent: map[uuid.UUID]int{}}
			zoneOf := map[uuid.UUID]string{}
			for _, zone := range zones {
				group := uuid.New()
				zoneOf[group] = zone
				repo.groups = append(repo.groups, groupActivity{GroupID: group, Count: 4, TimeZone: zone})
			}
			summary := newWeeklySummary(repo, nil, logger.New("test"))
			summary.dispatcher = repo
			for _, at := range []time.Time{tc.at, tc.at.Add(30 * time.Minute)} {
				summary.RunAt(at)
			}

			got := map[string]int{}
			for group, n := range repo.sent {
				got[zoneOf[group]] += n
			}
			want := map[string]int{}
			if tc.want != "" {
				want[tc.want] = 1
			}
			assert.Equal(t, want, got)
		})
	}
}

// The server was down at nine on Monday, for a deploy or an outage: the
// week's summary comes later that morning, not a week later; past noon it is
// no longer news. A server that was up at nine sends nothing later, also to
// someone who has already dismissed it.
func TestWeeklySummary_AMissedHourIsMadeUpThatMorning(t *testing.T) {
	monday := func(hour, minute int) time.Time {
		return time.Date(2027, time.January, 11, hour, minute, 0, 0, time.UTC)
	}
	for _, tc := range []struct {
		started, run time.Time
		want         int
	}{
		{monday(9, 20), monday(10, 0), 1},
		{monday(10, 50), monday(11, 0), 1},
		{monday(11, 50), monday(12, 0), 0},
		{monday(21, 50), monday(22, 0), 0},
		{monday(8, 50), monday(9, 0), 1},
		{monday(8, 50), monday(10, 0), 0},
	} {
		group := uuid.New()
		repo := &weeklyHouseholdsFake{sent: map[uuid.UUID]int{}, groups: []groupActivity{{GroupID: group, Count: 4, TimeZone: "UTC"}}}
		summary := newWeeklySummary(repo, nil, logger.New("test")).WithClock(func() time.Time { return tc.started })
		summary.dispatcher = repo
		summary.RunAt(tc.run)
		assert.Equal(t, tc.want, repo.sent[group], "up since %s, run at %s", tc.started, tc.run)
	}
}
