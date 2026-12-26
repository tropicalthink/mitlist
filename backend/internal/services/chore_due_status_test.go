package services

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

// "Today" ends at the household's midnight: at 20:00 in Kolkata a turn due
// at 01:00 the next local day is not due today, though it is the same UTC day.
func TestDueStatus_HouseholdDay(t *testing.T) {
	kolkata, _ := time.LoadLocation("Asia/Kolkata")
	now := time.Date(2027, time.January, 10, 20, 0, 0, 0, kolkata)
	tomorrowEarly := time.Date(2027, time.January, 11, 1, 0, 0, 0, kolkata)
	tonight := time.Date(2027, time.January, 10, 23, 0, 0, 0, kolkata)
	earlier := time.Date(2027, time.January, 10, 9, 0, 0, 0, kolkata)

	assert.Equal(t, "due_soon", dueStatus(&models.ChoreAssignment{DueDate: &tomorrowEarly}, false, now, 3))
	assert.Equal(t, "due_today", dueStatus(&models.ChoreAssignment{DueDate: &tonight}, false, now, 3))
	assert.Equal(t, "overdue", dueStatus(&models.ChoreAssignment{DueDate: &earlier}, false, now, 3))
}

// A "log when done" chore is due on a day, stored as the household's
// midnight: it is due today all that day and overdue only from the next
// one. A timed turn is overdue from its moment.
func TestListCurrentChores_DayOnlyTurnIsDueTodayAllDay(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()
	zone := "America/Los_Angeles"
	la, err := time.LoadLocation(zone)
	require.NoError(t, err)
	now := time.Now().In(la)
	todayMidnight := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, la)
	yesterdayMidnight := todayMidnight.AddDate(0, 0, -1)
	minuteAgo := now.Add(-time.Minute)

	turn := func(name string, dayOnly bool, due time.Time) models.CurrentChore {
		choreID := uuid.New()
		return models.CurrentChore{
			Chore: models.Chore{ID: choreID, GroupID: groupID, Name: name, TrackDateOnly: dayOnly, IsActive: true},
			PendingAssignment: &models.ChoreAssignment{
				ID: uuid.New(), ChoreID: choreID, UserID: user.ID, Status: "pending",
				DueDate: &due, AssignedAt: yesterdayMidnight,
			},
		}
	}
	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)
	groupRepo.On("GetMembership", mock.Anything, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("ListCurrentChoresByGroup", mock.Anything, groupID, 50, 0).Return([]models.CurrentChore{
		turn("Water plants", true, todayMidnight),
		turn("Bins", true, yesterdayMidnight),
		turn("Feed the cat", false, minuteAgo),
	}, zone, nil)

	current, err := svc.ListCurrentChores(ctx, user, groupID, 50, 0, 7)
	require.NoError(t, err)
	status := map[string]string{}
	for _, c := range current {
		status[c.Chore.Name] = c.DueStatus
	}
	assert.Equal(t, map[string]string{
		"Water plants": "due_today",
		"Bins":         "overdue",
		"Feed the cat": "overdue",
	}, status)
}
