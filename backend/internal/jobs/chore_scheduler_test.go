package jobs

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
)

type mockChoreSchedulerRepo struct {
	mock.Mock
}

func (m *mockChoreSchedulerRepo) ListActiveScheduledChores(ctx context.Context) ([]scheduledChore, error) {
	args := m.Called(ctx)
	return args.Get(0).([]scheduledChore), args.Error(1)
}

// RotationContext answers from an expectation when a test set one; without
// one nobody is away and nothing has been done.
func (m *mockChoreSchedulerRepo) RotationContext(ctx context.Context, groupID uuid.UUID, today time.Time) (*choreschedule.Ledger, error) {
	for _, call := range m.ExpectedCalls {
		if call.Method == "RotationContext" {
			args := m.Called(ctx, groupID, today)
			ledger, _ := args.Get(0).(*choreschedule.Ledger)
			return ledger, args.Error(1)
		}
	}
	return choreschedule.NewLedger(today), nil
}

func (m *mockChoreSchedulerRepo) GetRotationState(ctx context.Context, choreID uuid.UUID) (*models.ChoreRotationState, error) {
	args := m.Called(ctx, choreID)
	v := args.Get(0)
	if v == nil {
		return nil, args.Error(1)
	}
	return v.(*models.ChoreRotationState), args.Error(1)
}

func (m *mockChoreSchedulerRepo) ScheduleChore(ctx context.Context, assignment *models.ChoreAssignment, stateID uuid.UUID, nextIndex int) error {
	args := m.Called(ctx, assignment, stateID, nextIndex)
	return args.Error(0)
}

func TestChoreScheduler_Run(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreSchedulerRepo)

	choreID := uuid.MustParse("11111111-1111-1111-1111-111111111111")
	userA := uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
	userB := uuid.MustParse("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
	stateID := uuid.MustParse("22222222-2222-2222-2222-222222222222")

	chores := []scheduledChore{
		{Chore: models.Chore{ID: choreID, Name: "Dishes"}},
	}

	state := &models.ChoreRotationState{
		ID:           stateID,
		ChoreID:      choreID,
		MemberOrder:  []uuid.UUID{userA, userB},
		CurrentIndex: 0,
	}

	var captured *models.ChoreAssignment
	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(state, nil)
	repo.On("ScheduleChore", mock.Anything, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		captured = a
		return a.ChoreID == choreID
	}), stateID, 1).Return(nil)

	scheduler := newChoreScheduler(repo, log)
	scheduler.Run()

	repo.AssertExpectations(t)
	assert.NotNil(t, captured)
	assert.Equal(t, userA, captured.UserID)
}

func TestChoreScheduler_Run_NoRotationState(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreSchedulerRepo)

	choreID := uuid.MustParse("11111111-1111-1111-1111-111111111111")
	chores := []scheduledChore{{Chore: models.Chore{ID: choreID}}}

	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(nil, pgx.ErrNoRows)

	scheduler := newChoreScheduler(repo, log)
	scheduler.Run()

	repo.AssertExpectations(t)
	repo.AssertNotCalled(t, "ScheduleChore")
}

func TestChoreScheduler_Run_EmptyMemberOrder(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreSchedulerRepo)

	choreID := uuid.MustParse("11111111-1111-1111-1111-111111111111")
	chores := []scheduledChore{{Chore: models.Chore{ID: choreID}}}

	state := &models.ChoreRotationState{
		ID:           uuid.New(),
		ChoreID:      choreID,
		MemberOrder:  []uuid.UUID{},
		CurrentIndex: 0,
	}

	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(state, nil)

	scheduler := newChoreScheduler(repo, log)
	scheduler.Run()

	repo.AssertExpectations(t)
	repo.AssertNotCalled(t, "ScheduleChore")
}

func TestChoreScheduler_Run_DeterministicRotation(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreSchedulerRepo)

	choreID := uuid.MustParse("11111111-1111-1111-1111-111111111111")
	users := []uuid.UUID{
		uuid.MustParse("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
		uuid.MustParse("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
		uuid.MustParse("cccccccc-cccc-cccc-cccc-cccccccccccc"),
	}
	stateID := uuid.MustParse("22222222-2222-2222-2222-222222222222")

	chores := []scheduledChore{{Chore: models.Chore{ID: choreID}}}

	for i, expectedUser := range users {
		state := &models.ChoreRotationState{
			ID:           stateID,
			ChoreID:      choreID,
			MemberOrder:  users,
			CurrentIndex: i,
		}

		repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil).Once()
		repo.On("GetRotationState", mock.Anything, choreID).Return(state, nil).Once()
		nextIndex := (i + 1) % len(users)
		repo.On("ScheduleChore", mock.Anything, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
			return a.UserID == expectedUser
		}), stateID, nextIndex).Return(nil).Once()

		scheduler := newChoreScheduler(repo, log)
		scheduler.Run()
	}

	repo.AssertExpectations(t)
}

// A least-done chore goes to whoever did the least work per day home, not to the
// member next in the rotation.
func TestChoreScheduler_Run_LeastDoneGoesToLeastWork(t *testing.T) {
	repo := new(mockChoreSchedulerRepo)
	choreID, stateID := uuid.New(), uuid.New()
	userA, userB := uuid.New(), uuid.New()
	chores := []scheduledChore{{Chore: models.Chore{ID: choreID, AssignmentType: "who-least-did-first", Frequency: "weekly"}}}
	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(&models.ChoreRotationState{
		ID: stateID, ChoreID: choreID, MemberOrder: []uuid.UUID{userA, userB}, CurrentIndex: 0,
	}, nil)
	ledger := choreschedule.NewLedger(time.Now())
	ledger.Members[userA] = choreschedule.Presence{Joined: time.Now().AddDate(0, -2, 0)}
	ledger.Members[userB] = choreschedule.Presence{Joined: time.Now().AddDate(0, -2, 0)}
	ledger.Add(userA, time.Now(), 8)
	ledger.Add(userB, time.Now(), 2)
	repo.On("RotationContext", mock.Anything, mock.Anything, mock.Anything).Return(ledger, nil)
	var captured *models.ChoreAssignment
	repo.On("ScheduleChore", mock.Anything, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		captured = a
		return true
	}), stateID, 0).Return(nil)

	newChoreScheduler(repo, logger.New("test")).Run()

	repo.AssertExpectations(t)
	assert.Equal(t, userB, captured.UserID)
}

// The scheduler passes over someone away on the new turn's day.
func TestChoreScheduler_Run_PassesOverSomeoneAway(t *testing.T) {
	repo := new(mockChoreSchedulerRepo)
	choreID, stateID := uuid.New(), uuid.New()
	userA, userB := uuid.New(), uuid.New()
	chores := []scheduledChore{{Chore: models.Chore{ID: choreID, AssignmentType: "round-robin", Frequency: "weekly"}}}
	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(&models.ChoreRotationState{
		ID: stateID, ChoreID: choreID, MemberOrder: []uuid.UUID{userA, userB}, CurrentIndex: 0,
	}, nil)
	ledger := choreschedule.NewLedger(time.Now())
	ledger.Members[userA] = choreschedule.Presence{
		Joined: time.Now().AddDate(0, -2, 0),
		Away:   []choreschedule.DateRange{{Start: time.Now().AddDate(0, 0, -1), End: time.Now().AddDate(0, 0, 30)}},
	}
	repo.On("RotationContext", mock.Anything, mock.Anything, mock.Anything).Return(ledger, nil)
	var captured *models.ChoreAssignment
	repo.On("ScheduleChore", mock.Anything, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		captured = a
		return true
	}), stateID, 0).Return(nil)

	newChoreScheduler(repo, logger.New("test")).Run()

	repo.AssertExpectations(t)
	assert.Equal(t, userB, captured.UserID)
}

// A random chore can go to anyone in the rotation.
func TestChoreScheduler_Run_RandomPicksFromRotation(t *testing.T) {
	defer func(orig func(int) int) { choreschedule.RandIntN = orig }(choreschedule.RandIntN)
	choreschedule.RandIntN = func(n int) int { return n - 1 }
	repo := new(mockChoreSchedulerRepo)
	choreID, stateID := uuid.New(), uuid.New()
	userA, userB, userC := uuid.New(), uuid.New(), uuid.New()
	chores := []scheduledChore{{Chore: models.Chore{ID: choreID, AssignmentType: "random", Frequency: "weekly"}}}
	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(&models.ChoreRotationState{
		ID: stateID, ChoreID: choreID, MemberOrder: []uuid.UUID{userA, userB, userC}, CurrentIndex: 0,
	}, nil)
	var captured *models.ChoreAssignment
	repo.On("ScheduleChore", mock.Anything, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		captured = a
		return true
	}), stateID, 0).Return(nil)

	newChoreScheduler(repo, logger.New("test")).Run()

	repo.AssertExpectations(t)
	assert.Equal(t, userC, captured.UserID)
}

// A date-only daily chore falls due at the household's midnight, not UTC's.
func TestChoreScheduler_Run_DueDateIsHouseholdMidnight(t *testing.T) {
	repo := new(mockChoreSchedulerRepo)
	choreID, stateID, userA := uuid.New(), uuid.New(), uuid.New()
	chores := []scheduledChore{{
		Chore:    models.Chore{ID: choreID, AssignmentType: "round-robin", Frequency: "daily", PeriodInterval: 1, TrackDateOnly: true},
		TimeZone: "Asia/Kolkata",
	}}
	repo.On("ListActiveScheduledChores", mock.Anything).Return(chores, nil)
	repo.On("GetRotationState", mock.Anything, choreID).Return(&models.ChoreRotationState{
		ID: stateID, ChoreID: choreID, MemberOrder: []uuid.UUID{userA},
	}, nil)
	var captured *models.ChoreAssignment
	repo.On("ScheduleChore", mock.Anything, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		captured = a
		return true
	}), stateID, 0).Return(nil)

	newChoreScheduler(repo, logger.New("test")).Run()

	kolkata, _ := time.LoadLocation("Asia/Kolkata")
	due := captured.DueDate.In(kolkata)
	assert.Equal(t, 0, due.Hour(), "due %s", due)
	assert.Equal(t, 0, due.Minute(), "due %s", due)
	tomorrow := time.Now().In(kolkata).AddDate(0, 0, 1)
	assert.Equal(t, tomorrow.Day(), due.Day())
}

// With two API nodes both run the nightly scheduler; the one that finds the
// turn already made by the other is not a failure (no error report).
func TestChoreScheduler_ATurnTheOtherServerMadeIsNotAFailure(t *testing.T) {
	repo := new(mockChoreSchedulerRepo)
	choreID := uuid.New()
	state := &models.ChoreRotationState{ID: uuid.New(), ChoreID: choreID, MemberOrder: []uuid.UUID{uuid.New()}}
	repo.On("GetRotationState", mock.Anything, choreID).Return(state, nil)
	repo.On("ScheduleChore", mock.Anything, mock.Anything, state.ID, mock.Anything).Return(errChoreAlreadyScheduled)

	s := newChoreScheduler(repo, logger.New("test"))
	assert.NoError(t, s.scheduleChore(context.Background(), scheduledChore{Chore: models.Chore{ID: choreID, Name: "Dishes", Frequency: "weekly"}}))
}
