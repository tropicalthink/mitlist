package services

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

func TestCalendarService_GetCalendar_BatchesRecipeAndChoreLookups(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	user := &models.User{ID: uuid.New()}
	from := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
	to := from.Add(7 * 24 * time.Hour)

	recipeID := uuid.New()
	planID := uuid.New()
	assignmentID := uuid.New()
	choreID := uuid.New()
	due := from.Add(24 * time.Hour)

	mpRepo := new(mocks.MockMealPlanRepo)
	recipeRepo := new(mocks.MockRecipeRepo)
	choreRepo := new(mocks.MockChoreRepo)
	financeRepo := new(mocks.MockFinanceRepo)
	groupRepo := new(mocks.MockGroupRepo)
	pinwallRepo := new(mocks.MockCalendarPinwallRepo)
	listRepo := new(mocks.MockCalendarListRepo)

	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	mpRepo.On("ListMealPlansByGroup", mock.Anything, groupID, from, to).Return([]models.MealPlan{{
		ID: planID, GroupID: groupID, Date: from, RecipeID: &recipeID,
	}}, nil)
	recipeRepo.On("GetReadableRecipesByIDs", mock.Anything, []uuid.UUID{recipeID}, mock.Anything, mock.Anything).Return(map[uuid.UUID]*models.Recipe{
		recipeID: {ID: recipeID, Title: "Pasta"},
	}, nil)
	choreRepo.On("ListDueAssignmentsByGroup", mock.Anything, groupID, from, mock.Anything).Return([]models.ChoreAssignment{{
		ID: assignmentID, ChoreID: choreID, UserID: user.ID, Status: "pending", DueDate: &due, ChoreName: "Dishes",
	}}, nil)
	financeRepo.On("ListRecurringExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	pinwallRepo.On("ListPostsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	financeRepo.On("ListExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	listRepo.On("ListListsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)

	svc := NewCalendarService(mpRepo, recipeRepo, choreRepo, financeRepo, groupRepo, pinwallRepo, listRepo)
	events, err := svc.GetCalendar(ctx, user, groupID, CalendarRange{Start: from, End: to.AddDate(0, 0, 1), FirstDay: from, LastDay: to})
	require.NoError(t, err)
	require.Len(t, events, 2)

	mealEvent := events[0]
	assert.Equal(t, models.EventTypeMealPlan, mealEvent.Type)
	assert.Equal(t, "Pasta", mealEvent.Title)

	choreEvent := events[1]
	assert.Equal(t, models.EventTypeChore, choreEvent.Type)
	assert.Equal(t, "Dishes", choreEvent.Title)

	recipeRepo.AssertExpectations(t)
	recipeRepo.AssertNotCalled(t, "GetRecipeByID", mock.Anything, recipeID)
	choreRepo.AssertNotCalled(t, "GetChoreByID", mock.Anything, choreID)
}

// A meal from a housemate's private recipe has no title of its own: the app
// names it by its slot, and the export in the reader's language. It came as
// the English "Meal", which the app and the export showed as it was.
func TestCalendarService_MealFromAPrivateRecipeHasNoEnglishTitle(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	user := &models.User{ID: uuid.New()}
	from := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
	to := from.Add(7 * 24 * time.Hour)
	recipeID := uuid.New()

	mpRepo := new(mocks.MockMealPlanRepo)
	recipeRepo := new(mocks.MockRecipeRepo)
	choreRepo := new(mocks.MockChoreRepo)
	financeRepo := new(mocks.MockFinanceRepo)
	groupRepo := new(mocks.MockGroupRepo)
	pinwallRepo := new(mocks.MockCalendarPinwallRepo)
	listRepo := new(mocks.MockCalendarListRepo)

	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	mpRepo.On("ListMealPlansByGroup", mock.Anything, groupID, from, to).Return([]models.MealPlan{{
		ID: uuid.New(), GroupID: groupID, Date: from, Slot: "dinner", RecipeID: &recipeID,
	}}, nil)
	recipeRepo.On("GetReadableRecipesByIDs", mock.Anything, []uuid.UUID{recipeID}, mock.Anything, mock.Anything).
		Return(map[uuid.UUID]*models.Recipe{}, nil)
	choreRepo.On("ListDueAssignmentsByGroup", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	financeRepo.On("ListRecurringExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	pinwallRepo.On("ListPostsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	financeRepo.On("ListExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	listRepo.On("ListListsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)

	svc := NewCalendarService(mpRepo, recipeRepo, choreRepo, financeRepo, groupRepo, pinwallRepo, listRepo)
	events, err := svc.GetCalendar(ctx, user, groupID, CalendarRange{Start: from, End: to.AddDate(0, 0, 1), FirstDay: from, LastDay: to})
	require.NoError(t, err)
	require.Len(t, events, 1)
	assert.Equal(t, models.EventTypeMealPlan, events[0].Type)
	assert.Empty(t, events[0].Title)
	assert.Equal(t, "dinner", events[0].MealPlan.Slot)
}

func TestCalendarService_RunsIndependentQueriesConcurrently(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	user := &models.User{ID: uuid.New()}
	from := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
	to := from.Add(7 * 24 * time.Hour)

	mpRepo := new(mocks.MockMealPlanRepo)
	recipeRepo := new(mocks.MockRecipeRepo)
	choreRepo := new(mocks.MockChoreRepo)
	financeRepo := new(mocks.MockFinanceRepo)
	groupRepo := new(mocks.MockGroupRepo)
	pinwallRepo := new(mocks.MockCalendarPinwallRepo)
	listRepo := new(mocks.MockCalendarListRepo)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).
		Return(&models.GroupMembership{Role: "member"}, nil)

	started := make(chan string, 6)
	release := make(chan struct{})
	block := func(name string) func(mock.Arguments) {
		return func(mock.Arguments) {
			started <- name
			<-release
		}
	}
	mpRepo.On("ListMealPlansByGroup", mock.Anything, groupID, from, to).
		Run(block("meals")).Return([]models.MealPlan{}, nil)
	recipeRepo.On("GetReadableRecipesByIDs", mock.Anything, []uuid.UUID{}, mock.Anything, mock.Anything).
		Return(map[uuid.UUID]*models.Recipe{}, nil)
	choreRepo.On("ListDueAssignmentsByGroup", mock.Anything, groupID, from, mock.Anything).
		Run(block("chores")).Return([]models.ChoreAssignment{}, nil)
	financeRepo.On("ListRecurringExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).
		Run(block("recurring")).Return([]models.RecurringExpense{}, nil)
	pinwallRepo.On("ListPostsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).
		Run(block("pinwall")).Return([]models.PinwallPost{}, nil)
	financeRepo.On("ListExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).
		Run(block("expenses")).Return([]models.Expense{}, nil)
	listRepo.On("ListListsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).
		Run(block("lists")).Return([]models.List{}, nil)

	svc := NewCalendarService(mpRepo, recipeRepo, choreRepo, financeRepo, groupRepo, pinwallRepo, listRepo)
	done := make(chan error, 1)
	go func() {
		_, err := svc.GetCalendar(ctx, user, groupID, CalendarRange{Start: from, End: to.AddDate(0, 0, 1), FirstDay: from, LastDay: to})
		done <- err
	}()

	seen := make(map[string]bool, 6)
	timer := time.NewTimer(2 * time.Second)
	defer timer.Stop()
	for len(seen) < 6 {
		select {
		case name := <-started:
			seen[name] = true
		case <-timer.C:
			close(release)
			t.Fatalf("only %d independent queries started before release", len(seen))
		}
	}
	close(release)

	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(2 * time.Second):
		t.Fatal("calendar query did not finish after releasing repositories")
	}
}

func TestCalendarService_GetCalendar_IncludesListReminders(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	user := &models.User{ID: uuid.New()}
	from := time.Date(2026, 9, 14, 0, 0, 0, 0, time.UTC)
	to := from.Add(7 * 24 * time.Hour)

	pendingID := uuid.New()
	sentID := uuid.New()
	pendingAt := from.Add(36 * time.Hour)
	sentAt := from.Add(12 * time.Hour)
	deliveredAt := sentAt.Add(time.Minute)

	mpRepo := new(mocks.MockMealPlanRepo)
	recipeRepo := new(mocks.MockRecipeRepo)
	choreRepo := new(mocks.MockChoreRepo)
	financeRepo := new(mocks.MockFinanceRepo)
	groupRepo := new(mocks.MockGroupRepo)
	pinwallRepo := new(mocks.MockCalendarPinwallRepo)
	listRepo := new(mocks.MockCalendarListRepo)

	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	mpRepo.On("ListMealPlansByGroup", mock.Anything, groupID, from, to).Return(nil, nil)
	recipeRepo.On("GetReadableRecipesByIDs", mock.Anything, []uuid.UUID{}, mock.Anything, mock.Anything).Return(map[uuid.UUID]*models.Recipe{}, nil)
	choreRepo.On("ListDueAssignmentsByGroup", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	financeRepo.On("ListRecurringExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	pinwallRepo.On("ListPostsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	financeRepo.On("ListExpensesByDateRange", mock.Anything, groupID, from, mock.Anything).Return(nil, nil)
	listRepo.On("ListListsByGroupAndRemindAtRange", mock.Anything, groupID, from, mock.Anything).Return([]models.List{
		{ID: sentID, GroupID: groupID, Name: "Groceries", Type: "shopping", RemindAt: &sentAt, ReminderSentAt: &deliveredAt},
		{ID: pendingID, GroupID: groupID, Name: "Packing", Type: "todo", RemindAt: &pendingAt},
		{ID: uuid.New(), GroupID: groupID, Name: "No reminder", Type: "todo"},
	}, nil)

	svc := NewCalendarService(mpRepo, recipeRepo, choreRepo, financeRepo, groupRepo, pinwallRepo, listRepo)
	events, err := svc.GetCalendar(ctx, user, groupID, CalendarRange{Start: from, End: to.AddDate(0, 0, 1), FirstDay: from, LastDay: to})
	require.NoError(t, err)
	require.Len(t, events, 2)

	sent := events[0]
	assert.Equal(t, models.EventTypeListReminder, sent.Type)
	assert.Equal(t, "list_reminder_"+sentID.String(), sent.ID)
	assert.Equal(t, "Groceries", sent.Title)
	assert.Equal(t, sentAt, sent.Date)
	assert.Equal(t, groupID, sent.GroupID)
	require.NotNil(t, sent.ListReminder)
	assert.Equal(t, sentID, sent.ListReminder.ListID)
	assert.Equal(t, "Groceries", sent.ListReminder.ListName)
	assert.Equal(t, "shopping", sent.ListReminder.ListType)
	assert.True(t, sent.ListReminder.Sent)

	pending := events[1]
	assert.Equal(t, models.EventTypeListReminder, pending.Type)
	assert.Equal(t, pendingAt, pending.Date)
	require.NotNil(t, pending.ListReminder)
	assert.Equal(t, pendingID, pending.ListReminder.ListID)
	assert.False(t, pending.ListReminder.Sent)

	listRepo.AssertExpectations(t)
}

// Bare dates are days of the household's calendar: a Tokyo household's week
// starts at Tokyo midnight, not at UTC midnight nine hours later.
func TestCalendarDayRange_HouseholdMidnights(t *testing.T) {
	groupRepo := new(mocks.MockGroupRepo)
	groupID := uuid.New()
	groupRepo.On("HouseholdTimeZone", mock.Anything, groupID).Return("Asia/Tokyo", nil)
	svc := NewCalendarService(nil, nil, nil, nil, groupRepo, nil, nil)

	rng, err := svc.DayRange(context.Background(), groupID, time.Date(2027, 1, 4, 0, 0, 0, 0, time.UTC), time.Date(2027, 1, 10, 0, 0, 0, 0, time.UTC))
	require.NoError(t, err)
	assert.Equal(t, "2027-01-03T15:00:00Z", rng.Start.UTC().Format(time.RFC3339))
	assert.Equal(t, "2027-01-10T15:00:00Z", rng.End.UTC().Format(time.RFC3339))
	assert.Equal(t, "2027-01-10", rng.LastDay.Format(time.DateOnly))
}

// A reader's local bounds keep their own days for meal plans.
func TestCalendarInstantRange_ReaderDays(t *testing.T) {
	start, _ := time.Parse(time.RFC3339, "2027-01-04T00:00:00+09:00")
	end, _ := time.Parse(time.RFC3339, "2027-01-11T00:00:00+09:00")
	rng := InstantRange(start, end)
	assert.Equal(t, "2027-01-04", rng.FirstDay.Format(time.DateOnly))
	assert.Equal(t, "2027-01-10", rng.LastDay.Format(time.DateOnly))
}

// One read covers at most MaxCalendarSpan.
func TestCalendar_RefusesHugeRange(t *testing.T) {
	svc := NewCalendarService(nil, nil, nil, nil, new(mocks.MockGroupRepo), nil, nil)
	start := time.Date(2020, 1, 1, 0, 0, 0, 0, time.UTC)
	_, err := svc.GetCalendar(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), InstantRange(start, start.AddDate(5, 0, 0)))
	var ve *api.ValidationError
	require.ErrorAs(t, err, &ve)
}
