package jobs

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
)

type mockChoreReminderRepo struct {
	mock.Mock
}

func (m *mockChoreReminderRepo) ListUnremindedTurns(ctx context.Context, cutoff time.Time) ([]unremindedTurn, error) {
	args := m.Called(ctx, cutoff)
	return args.Get(0).([]unremindedTurn), args.Error(1)
}

func (m *mockChoreReminderRepo) ClaimReminders(ctx context.Context, ids []uuid.UUID) ([]models.ChoreAssignment, error) {
	args := m.Called(ctx, ids)
	return args.Get(0).([]models.ChoreAssignment), args.Error(1)
}

// nineUTC is 09:00 in a household on UTC.
func nineUTC() time.Time { return time.Date(2027, time.January, 11, 9, 0, 0, 0, time.UTC) }

func (m *mockChoreReminderRepo) GetChoreName(ctx context.Context, choreID uuid.UUID) (string, error) {
	args := m.Called(ctx, choreID)
	return args.String(0), args.Error(1)
}

func (m *mockChoreReminderRepo) GetChoreHousehold(ctx context.Context, choreID uuid.UUID) (uuid.UUID, string, error) {
	args := m.Called(ctx, choreID)
	return args.Get(0).(uuid.UUID), args.String(1), args.Error(2)
}

func (m *mockChoreReminderRepo) GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	args := m.Called(ctx, userID, groupID)
	if p := args.Get(0); p != nil {
		return p.(*models.NotificationPreference), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *mockChoreReminderRepo) MarkReminderSent(ctx context.Context, assignmentID uuid.UUID, sentAt time.Time) error {
	args := m.Called(ctx, assignmentID, sentAt)
	return args.Error(0)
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

func TestChoreReminder_Run(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreReminderRepo)
	pusher := new(mockPusher)

	assignmentID := uuid.New()
	choreID := uuid.New()
	userID := uuid.New()
	groupID := uuid.New()

	assignments := []models.ChoreAssignment{
		{ID: assignmentID, ChoreID: choreID, UserID: userID, DueDate: pointerToTime(time.Now().UTC().Add(12 * time.Hour))},
	}

	repo.On("ListUnremindedTurns", mock.Anything, mock.AnythingOfType("time.Time")).Return([]unremindedTurn{{ID: assignmentID, TimeZone: "UTC"}}, nil)
	repo.On("ClaimReminders", mock.Anything, []uuid.UUID{assignmentID}).Return(assignments, nil)
	repo.On("GetChoreHousehold", mock.Anything, choreID).Return(groupID, "UTC", nil)
	repo.On("GetUserPreference", mock.Anything, userID, groupID).Return(&models.NotificationPreference{
		UserID:        userID,
		GroupID:       groupID,
		ChoreDue:      true,
		ChoreDueDayOf: true,
		PushEnabled:   true,
	}, nil)
	repo.On("GetChoreName", mock.Anything, choreID).Return("Dishes", nil)
	repo.On("MarkReminderSent", mock.Anything, assignmentID, mock.AnythingOfType("time.Time")).Return(nil)
	pusher.On("SendToUser", userID, mock.AnythingOfType("string")).Return(nil)

	reminder := newChoreReminder(repo, pusher, log)
	reminder.now = nineUTC
	reminder.Run()

	repo.AssertExpectations(t)
	pusher.AssertExpectations(t)
}

func TestChoreReminder_Run_ListError(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreReminderRepo)
	pusher := new(mockPusher)

	repo.On("ListUnremindedTurns", mock.Anything, mock.AnythingOfType("time.Time")).Return([]unremindedTurn{}, assert.AnError)

	reminder := newChoreReminder(repo, pusher, log)
	reminder.now = nineUTC
	reminder.Run()

	repo.AssertExpectations(t)
	pusher.AssertNotCalled(t, "SendToUser")
}

func TestChoreReminder_Run_RespectsChoreDueOptOut(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreReminderRepo)
	pusher := new(mockPusher)

	assignmentID := uuid.New()
	choreID := uuid.New()
	userID := uuid.New()
	groupID := uuid.New()

	assignments := []models.ChoreAssignment{
		{ID: assignmentID, ChoreID: choreID, UserID: userID, DueDate: pointerToTime(time.Now().UTC().Add(12 * time.Hour))},
	}

	repo.On("ListUnremindedTurns", mock.Anything, mock.AnythingOfType("time.Time")).Return([]unremindedTurn{{ID: assignmentID, TimeZone: "UTC"}}, nil)
	repo.On("ClaimReminders", mock.Anything, []uuid.UUID{assignmentID}).Return(assignments, nil)
	repo.On("GetChoreHousehold", mock.Anything, choreID).Return(groupID, "UTC", nil)
	repo.On("GetUserPreference", mock.Anything, userID, groupID).Return(&models.NotificationPreference{
		UserID:        userID,
		GroupID:       groupID,
		ChoreDue:      false,
		ChoreDueDayOf: false,
		PushEnabled:   true,
	}, nil)
	repo.On("MarkReminderSent", mock.Anything, assignmentID, mock.AnythingOfType("time.Time")).Return(nil)

	reminder := newChoreReminder(repo, pusher, log)
	reminder.now = nineUTC
	reminder.Run()

	repo.AssertExpectations(t)
	pusher.AssertNotCalled(t, "SendToUser")
}

func TestChoreReminder_Run_RespectsPushDisabled(t *testing.T) {
	log := logger.New("test")
	repo := new(mockChoreReminderRepo)
	pusher := new(mockPusher)

	assignmentID := uuid.New()
	choreID := uuid.New()
	userID := uuid.New()
	groupID := uuid.New()

	assignments := []models.ChoreAssignment{
		{ID: assignmentID, ChoreID: choreID, UserID: userID, DueDate: pointerToTime(time.Now().UTC().Add(12 * time.Hour))},
	}

	repo.On("ListUnremindedTurns", mock.Anything, mock.AnythingOfType("time.Time")).Return([]unremindedTurn{{ID: assignmentID, TimeZone: "UTC"}}, nil)
	repo.On("ClaimReminders", mock.Anything, []uuid.UUID{assignmentID}).Return(assignments, nil)
	repo.On("GetChoreHousehold", mock.Anything, choreID).Return(groupID, "UTC", nil)
	repo.On("GetUserPreference", mock.Anything, userID, groupID).Return(&models.NotificationPreference{
		UserID:        userID,
		GroupID:       groupID,
		ChoreDue:      true,
		ChoreDueDayOf: true,
		PushEnabled:   false,
	}, nil)
	repo.On("GetChoreName", mock.Anything, choreID).Return("Dishes", nil)
	repo.On("MarkReminderSent", mock.Anything, assignmentID, mock.AnythingOfType("time.Time")).Return(nil)

	reminder := newChoreReminder(repo, pusher, log)
	reminder.now = nineUTC
	reminder.Run()

	repo.AssertExpectations(t)
	pusher.AssertNotCalled(t, "SendToUser")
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

// reminderTurnsFake holds pending turns and remembers which had their
// reminder, like reminder_sent_at.
type reminderTurnsFake struct {
	turns []*fakeTurn
}

type fakeTurn struct {
	assignment models.ChoreAssignment
	groupID    uuid.UUID
	zone       string
	sent       bool
}

func (f *reminderTurnsFake) byChore(choreID uuid.UUID) *fakeTurn {
	for _, t := range f.turns {
		if t.assignment.ChoreID == choreID {
			return t
		}
	}
	return nil
}

func (f *reminderTurnsFake) ListUnremindedTurns(_ context.Context, cutoff time.Time) ([]unremindedTurn, error) {
	var due []unremindedTurn
	for _, t := range f.turns {
		if !t.sent && !t.assignment.DueDate.After(cutoff) {
			due = append(due, unremindedTurn{ID: t.assignment.ID, TimeZone: t.zone})
		}
	}
	return due, nil
}

func (f *reminderTurnsFake) ClaimReminders(_ context.Context, ids []uuid.UUID) ([]models.ChoreAssignment, error) {
	var claimed []models.ChoreAssignment
	for _, t := range f.turns {
		for _, id := range ids {
			if t.assignment.ID == id && !t.sent {
				claimed = append(claimed, t.assignment)
			}
		}
	}
	return claimed, nil
}

func (f *reminderTurnsFake) GetChoreName(context.Context, uuid.UUID) (string, error) {
	return "Dishes", nil
}

func (f *reminderTurnsFake) GetChoreHousehold(_ context.Context, choreID uuid.UUID) (uuid.UUID, string, error) {
	t := f.byChore(choreID)
	return t.groupID, t.zone, nil
}

func (f *reminderTurnsFake) GetUserPreference(_ context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	return models.DefaultNotificationPreference(userID, groupID), nil
}

func (f *reminderTurnsFake) MarkReminderSent(_ context.Context, assignmentID uuid.UUID, _ time.Time) error {
	for _, t := range f.turns {
		if t.assignment.ID == assignmentID {
			t.sent = true
		}
	}
	return nil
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
// in London and 17:00 UTC is 09:00 in Los Angeles. A second run in the same
// hour sends nothing more.
func TestChoreReminder_Run_AtNineInEachHousehold(t *testing.T) {
	zones := []string{"Europe/Berlin", "Europe/London", "America/Los_Angeles"}
	for _, tc := range []struct {
		utcHour int
		want    string
	}{
		{8, "Europe/Berlin"},
		{9, "Europe/London"},
		{17, "America/Los_Angeles"},
		{1, ""},
	} {
		t.Run(fmt.Sprintf("%02d:00 UTC", tc.utcHour), func(t *testing.T) {
			clock := time.Date(2027, time.January, 11, tc.utcHour, 0, 0, 0, time.UTC)
			repo := &reminderTurnsFake{}
			zoneOf := map[uuid.UUID]string{}
			for _, zone := range zones {
				user := uuid.New()
				zoneOf[user] = zone
				due := clock.Add(12 * time.Hour)
				repo.turns = append(repo.turns, &fakeTurn{
					assignment: models.ChoreAssignment{
						ID: uuid.New(), ChoreID: uuid.New(), UserID: user, Status: "pending", DueDate: &due,
					},
					groupID: uuid.New(),
					zone:    zone,
				})
			}
			pusher := &countingPusher{}
			reminder := newChoreReminder(repo, pusher, logger.New("test"))
			for _, at := range []time.Time{clock, clock.Add(30 * time.Minute)} {
				reminder.now = func() time.Time { return at }
				reminder.Run()
			}

			got := map[string]int{}
			for user, n := range pusher.sent {
				got[zoneOf[user]] += n
			}
			want := map[string]int{}
			if tc.want != "" {
				want[tc.want] = 1
			}
			assert.Equal(t, want, got)
		})
	}
}
