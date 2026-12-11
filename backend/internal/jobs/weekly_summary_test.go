package jobs

import (
	"context"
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
