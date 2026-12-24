package jobs

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// mockRecurringExpenseRepo is a mock for recurringExpenseRepo.
type mockRecurringExpenseRepo struct {
	mock.Mock
	// members is who lives in the household; nil reads as unknown.
	members []householdMember
}

var errMembersUnknown = errors.New("members unknown")

func (m *mockRecurringExpenseRepo) ListHouseholdMembers(context.Context, uuid.UUID) ([]householdMember, error) {
	if m.members == nil {
		return nil, errMembersUnknown
	}
	return m.members, nil
}

func (m *mockRecurringExpenseRepo) ListDueRecurringExpenses(ctx context.Context, now time.Time) ([]dueRecurringExpense, error) {
	args := m.Called(ctx, now)
	if v := args.Get(0); v != nil {
		return v.([]dueRecurringExpense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *mockRecurringExpenseRepo) ProcessRecurringExpense(ctx context.Context, expense *models.Expense, splits []models.Split, reID uuid.UUID, oldNextDue, nextDue time.Time, anchorDay int) error {
	args := m.Called(ctx, expense, splits, reID, oldNextDue, nextDue, anchorDay)
	return args.Error(0)
}

func TestRecurringExpenseJob_PayerOnlyMode(t *testing.T) {
	log := logger.New("test")
	repo := new(mockRecurringExpenseRepo)
	push := new(mockPusher)

	payerID := uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
	groupID := uuid.MustParse("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
	reID := uuid.MustParse("cccccccc-cccc-cccc-cccc-cccccccccccc")
	nextDue := time.Now().UTC().Add(-24 * time.Hour) // overdue

	re := models.RecurringExpense{
		ID:          reID,
		GroupID:     groupID,
		PayerID:     payerID,
		Amount:      1000,
		Description: "Rent",
		Currency:    "USD",
		Frequency:   "monthly",
		NextDue:     nextDue,
		IsActive:    true,
		SplitMode:   "payer_only",
		SplitInputs: nil,
	}

	repo.On("ListDueRecurringExpenses", mock.Anything, mock.Anything).Return([]dueRecurringExpense{{RecurringExpense: re}}, nil)
	repo.On("ProcessRecurringExpense",
		mock.Anything,
		mock.MatchedBy(func(e *models.Expense) bool {
			return e.BaseAmount == e.Amount && e.FxRate == 1 && e.BaseAmount > 0
		}),
		mock.MatchedBy(func(splits []models.Split) bool {
			return len(splits) == 1 &&
				splits[0].UserID == payerID &&
				splits[0].Amount == 1000 &&
				splits[0].IsSettled
		}),
		reID,
		nextDue,
		mock.Anything,
		mock.Anything,
	).Return(nil)
	push.On("BroadcastToGroup", groupID, mock.AnythingOfType("string")).Return(nil)

	job := newRecurringExpenseJob(repo, push, log)
	job.Run()

	repo.AssertExpectations(t)
}

func TestRecurringExpenseJob_EqualSplitMode(t *testing.T) {
	log := logger.New("test")
	repo := new(mockRecurringExpenseRepo)
	push := new(mockPusher)

	payerID := uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
	user2 := uuid.MustParse("22222222-2222-2222-2222-222222222222")
	user3 := uuid.MustParse("33333333-3333-3333-3333-333333333333")
	groupID := uuid.MustParse("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
	reID := uuid.MustParse("cccccccc-cccc-cccc-cccc-cccccccccccc")
	nextDue := time.Now().UTC().Add(-24 * time.Hour)

	re := models.RecurringExpense{
		ID:          reID,
		GroupID:     groupID,
		PayerID:     payerID,
		Amount:      100,
		Description: "Internet",
		Currency:    "USD",
		Frequency:   "monthly",
		NextDue:     nextDue,
		IsActive:    true,
		SplitMode:   "equal",
		SplitInputs: []models.RecurringSplitInput{
			{UserID: payerID},
			{UserID: user2},
			{UserID: user3},
		},
	}

	repo.On("ListDueRecurringExpenses", mock.Anything, mock.Anything).Return([]dueRecurringExpense{{RecurringExpense: re}}, nil)
	repo.On("ProcessRecurringExpense",
		mock.Anything,
		mock.MatchedBy(func(e *models.Expense) bool {
			return e.BaseAmount == e.Amount && e.FxRate == 1 && e.BaseAmount > 0
		}),
		mock.MatchedBy(func(splits []models.Split) bool {
			if len(splits) != 3 {
				return false
			}
			var total int64
			payerSettled := false
			for _, s := range splits {
				total += s.Amount
				if s.UserID == payerID && s.IsSettled {
					payerSettled = true
				}
			}
			return total == 100 && payerSettled
		}),
		reID,
		nextDue,
		mock.Anything,
		mock.Anything,
	).Return(nil)
	push.On("BroadcastToGroup", groupID, mock.AnythingOfType("string")).Return(nil)

	job := newRecurringExpenseJob(repo, push, log)
	job.Run()

	repo.AssertExpectations(t)
}

func TestRecurringExpenseJob_InvalidSplitConfigFallsBackToPayerOnly(t *testing.T) {
	log := logger.New("test")
	repo := new(mockRecurringExpenseRepo)
	push := new(mockPusher)

	payerID := uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
	groupID := uuid.MustParse("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
	reID := uuid.MustParse("cccccccc-cccc-cccc-cccc-cccccccccccc")
	nextDue := time.Now().UTC().Add(-24 * time.Hour)

	// Invalid: exact amounts don't sum to total
	re := models.RecurringExpense{
		ID:          reID,
		GroupID:     groupID,
		PayerID:     payerID,
		Amount:      100,
		Description: "Broken",
		Currency:    "USD",
		Frequency:   "monthly",
		NextDue:     nextDue,
		IsActive:    true,
		SplitMode:   "amount",
		SplitInputs: []models.RecurringSplitInput{
			{UserID: payerID, Amount: 40}, // only 40, should be 100
		},
	}

	repo.On("ListDueRecurringExpenses", mock.Anything, mock.Anything).Return([]dueRecurringExpense{{RecurringExpense: re}}, nil)
	// Should fall back to payer-only single split
	repo.On("ProcessRecurringExpense",
		mock.Anything,
		mock.AnythingOfType("*models.Expense"),
		mock.MatchedBy(func(splits []models.Split) bool {
			return len(splits) == 1 &&
				splits[0].UserID == payerID &&
				splits[0].Amount == 100 &&
				splits[0].IsSettled
		}),
		reID,
		nextDue,
		mock.Anything,
		mock.Anything,
	).Return(nil)
	push.On("BroadcastToGroup", groupID, mock.AnythingOfType("string")).Return(nil)

	job := newRecurringExpenseJob(repo, push, log)
	job.Run()

	repo.AssertExpectations(t)
}

func TestRecurringExpenseJob_LegacyEmptySplitMode(t *testing.T) {
	log := logger.New("test")
	repo := new(mockRecurringExpenseRepo)
	push := new(mockPusher)

	payerID := uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
	groupID := uuid.MustParse("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
	reID := uuid.MustParse("cccccccc-cccc-cccc-cccc-cccccccccccc")
	nextDue := time.Now().UTC().Add(-24 * time.Hour)

	// Legacy row: no split_mode set
	re := models.RecurringExpense{
		ID:          reID,
		GroupID:     groupID,
		PayerID:     payerID,
		Amount:      500,
		Description: "Legacy",
		Currency:    "USD",
		Frequency:   "monthly",
		NextDue:     nextDue,
		IsActive:    true,
		SplitMode:   "", // legacy empty
		SplitInputs: nil,
	}

	repo.On("ListDueRecurringExpenses", mock.Anything, mock.Anything).Return([]dueRecurringExpense{{RecurringExpense: re}}, nil)
	repo.On("ProcessRecurringExpense",
		mock.Anything,
		mock.AnythingOfType("*models.Expense"),
		mock.MatchedBy(func(splits []models.Split) bool {
			return len(splits) == 1 &&
				splits[0].UserID == payerID &&
				splits[0].Amount == 500 &&
				splits[0].IsSettled
		}),
		reID,
		nextDue,
		mock.Anything,
		mock.Anything,
	).Return(nil)
	push.On("BroadcastToGroup", groupID, mock.AnythingOfType("string")).Return(nil)

	job := newRecurringExpenseJob(repo, push, log)
	job.Run()

	repo.AssertExpectations(t)
}

func TestRecurringExpenseJob_EqualSplit_SumsCorrectly(t *testing.T) {
	// Direct unit test: 3 users, amount 100 → splits sum to 100, payer settled.
	log := logger.New("test")
	payerID := uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
	user2 := uuid.MustParse("22222222-2222-2222-2222-222222222222")
	user3 := uuid.MustParse("33333333-3333-3333-3333-333333333333")
	expenseID := uuid.New()
	now := time.Now().UTC()

	re := models.RecurringExpense{
		ID:        uuid.New(),
		PayerID:   payerID,
		Amount:    100,
		SplitMode: "equal",
		SplitInputs: []models.RecurringSplitInput{
			{UserID: payerID},
			{UserID: user2},
			{UserID: user3},
		},
	}

	job := newRecurringExpenseJob(nil, nil, log)
	splits := job.buildSplitsForRecurring(re, expenseID, now)

	require.Len(t, splits, 3)

	var total int64
	payerSettled := false
	for _, s := range splits {
		assert.Equal(t, expenseID, s.ExpenseID)
		assert.False(t, s.ID == uuid.Nil, "split ID should be set")
		total += s.Amount
		if s.UserID == payerID {
			payerSettled = s.IsSettled
		}
	}
	assert.Equal(t, int64(100), total, "splits must sum to expense amount")
	assert.True(t, payerSettled, "payer split must be settled")
}

// A monthly rule on the 31st in a household east of UTC stays on the last
// day of February in the household's calendar; stepped in UTC (where the
// 31st is the 30th, 15:00) it landed on the 1st of March.
func TestRecurringExpenseJob_MonthlyDayFollowsHouseholdCalendar(t *testing.T) {
	tokyo, _ := time.LoadLocation("Asia/Tokyo")
	repo := new(mockRecurringExpenseRepo)
	var dates []time.Time
	var anchors []int
	repo.On("ProcessRecurringExpense", mock.Anything, mock.MatchedBy(func(e *models.Expense) bool {
		dates = append(dates, e.Date)
		return true
	}), mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.MatchedBy(func(day int) bool {
		anchors = append(anchors, day)
		return true
	})).Return(nil)
	job := newRecurringExpenseJob(repo, nil, logger.New("test"))
	re := dueRecurringExpense{
		RecurringExpense: models.RecurringExpense{
			ID: uuid.New(), GroupID: uuid.New(), PayerID: uuid.New(), Amount: 1000,
			Description: "Rent", Currency: "JPY", Frequency: "monthly", IsActive: true,
			NextDue: time.Date(2027, time.January, 31, 0, 0, 0, 0, tokyo).UTC(),
		},
		TimeZone: "Asia/Tokyo",
	}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.March, 1, 12, 0, 0, 0, tokyo)))

	require.Len(t, dates, 2)
	assert.Equal(t, "2027-01-31", dates[0].In(tokyo).Format("2006-01-02"))
	assert.Equal(t, "2027-02-28", dates[1].In(tokyo).Format("2006-01-02"))
	assert.Equal(t, []int{31, 31}, anchors)
}

// The job pausing a rule (the person who pays it left) tells the household, so the
// bill does not stop without anyone knowing.
func TestRecurringExpenseJob_PauseNotifiesHousehold(t *testing.T) {
	repo := new(mockRecurringExpenseRepo)
	repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything).
		Return(errRecurringPartyLeft)
	dispatcher := &capturedDispatch{}
	job := &RecurringExpenseJob{repo: repo, dispatcher: dispatcher, log: logger.New("test")}
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: uuid.New(), Amount: 500,
		Description: "Internet", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: time.Date(2027, time.March, 9, 9, 0, 0, 0, time.UTC),
	}}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.March, 10, 9, 0, 0, 0, time.UTC)))

	assert.Equal(t, models.NotificationTypeRecurringExpensePaused, dispatcher.nType)
	assert.Equal(t, "Internet was paused: the person who pays it has left the household. Choose who pays now to resume it.", dispatcher.body)
	require.NotNil(t, dispatcher.payload.Copy)
	assert.Equal(t, "member_left", dispatcher.payload.Copy.Params["reason"])
}

// A rent due on the 1st is stored at the household's midnight. It is written,
// and the household told, at nine that morning, not at midnight.
func TestRecurringExpenseJob_BillArrivesInTheMorning(t *testing.T) {
	tokyo, _ := time.LoadLocation("Asia/Tokyo")
	repo := new(mockRecurringExpenseRepo)
	writes := 0
	var date time.Time
	repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything).
		Run(func(args mock.Arguments) { writes++; date = args.Get(1).(*models.Expense).Date }).Return(nil)
	job := newRecurringExpenseJob(repo, nil, logger.New("test"))
	re := dueRecurringExpense{
		RecurringExpense: models.RecurringExpense{
			ID: uuid.New(), GroupID: uuid.New(), PayerID: uuid.New(), Amount: 1000,
			Description: "Rent", Currency: "JPY", Frequency: "monthly", IsActive: true,
			NextDue: time.Date(2027, time.May, 1, 0, 0, 0, 0, tokyo).UTC(),
		},
		TimeZone: "Asia/Tokyo",
	}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.May, 1, 0, 30, 0, 0, tokyo)))
	assert.Zero(t, writes, "00:30: the household is asleep")

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.May, 1, 9, 0, 0, 0, tokyo)))
	assert.Equal(t, 1, writes, "09:00: written")
	// Dated its midnight, it was April's for a housemate in Europe.
	assert.Equal(t, "2027-05-01 00:00", date.UTC().Format("2006-01-02 15:04"))
}

// With two servers, the one that finds a rule already paused by the other
// says nothing: the household is told once, not twice.
func TestRecurringExpenseRepo_PauseAlreadyDoneElsewhereSendsNoNotice(t *testing.T) {
	pool, err := pgxmock.NewPool()
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	reID, groupID, payer := uuid.New(), uuid.New(), uuid.New()
	due := time.Date(2027, time.January, 1, 0, 0, 0, 0, time.UTC)
	pool.ExpectBegin()
	pool.ExpectQuery(`SELECT EXISTS`).WithArgs(groupID, pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"exists"}).AddRow(true))
	pool.ExpectQuery(`SELECT currency FROM groups`).WithArgs(groupID).
		WillReturnRows(pgxmock.NewRows([]string{"currency"}).AddRow("EUR"))
	pool.ExpectExec(`UPDATE recurring_expenses SET is_active = false`).WithArgs(reID, due).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	pool.ExpectCommit()

	err = (&recurringExpenseRepoImpl{db: pool}).ProcessRecurringExpense(context.Background(),
		&models.Expense{GroupID: groupID, PayerID: payer, Currency: "EUR"}, nil, reID, due, due.AddDate(0, 1, 0), 1)

	require.ErrorIs(t, err, errRecurringAlreadyProcessed)
	require.False(t, errors.Is(err, errRecurringPartyLeft), "the other server sent the notice")
}

// A rule the other server got to first is not a failure: nothing to report.
func TestRecurringExpenseJob_RuleTheOtherServerGotToIsNotAFailure(t *testing.T) {
	repo := new(mockRecurringExpenseRepo)
	repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything).
		Return(errRecurringAlreadyProcessed)
	dispatcher := &capturedDispatch{}
	job := &RecurringExpenseJob{repo: repo, dispatcher: dispatcher, log: logger.New("test")}
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: uuid.New(), Amount: 500,
		Description: "Internet", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: time.Now().Add(-24 * time.Hour), // a day ago: past its morning
	}}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Now()))
	assert.Empty(t, dispatcher.nType)
}

// Each charge of a recurring rule tells the household it was added, in the
// app's words for the same template ("Recurring expense added"); the rule is
// not new, so it never says so. Both the dispatcher and the push fallback.
func TestRecurringExpenseJob_ChargeIsAnnouncedAsAddedNotNew(t *testing.T) {
	// Midday: at night the bill and its news wait for the morning.
	now := time.Date(2026, time.May, 12, 12, 0, 0, 0, time.UTC)
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: uuid.New(), Amount: 500,
		Description: "Internet", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: now.Add(-24 * time.Hour), // a day ago: past its morning
	}}
	written := func() *mockRecurringExpenseRepo {
		repo := new(mockRecurringExpenseRepo)
		repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything).
			Return(nil)
		return repo
	}

	dispatcher := &capturedDispatch{}
	job := &RecurringExpenseJob{repo: written(), dispatcher: dispatcher, log: logger.New("test")}
	require.NoError(t, job.processRecurringExpense(context.Background(), re, now))
	assert.Equal(t, models.NotificationTypeRecurringExpenseCreated, dispatcher.nType)
	assert.Equal(t, "Recurring expense added", dispatcher.title)
	assert.Equal(t, "Internet was added.", dispatcher.body)

	var pushed string
	pusher := new(mockPusher)
	pusher.On("BroadcastToGroup", re.GroupID, mock.Anything).Run(func(args mock.Arguments) {
		pushed = args.String(1)
	}).Return(nil)
	require.NoError(t, newRecurringExpenseJob(written(), pusher, logger.New("test")).
		processRecurringExpense(context.Background(), re, now))
	assert.Contains(t, pushed, `"title":"Recurring expense added"`)
	assert.Contains(t, pushed, `"body":"Internet was added."`)
}
