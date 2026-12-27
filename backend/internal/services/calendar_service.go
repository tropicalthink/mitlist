package services

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// CalendarService aggregates meal plans, chores, expenses and reminders into calendar events.
type CalendarService struct {
	mealPlanRepo repositories.MealPlanRepoIface
	recipeRepo   repositories.RecipeRepoIface
	choreRepo    repositories.ChoreRepo
	financeRepo  repositories.FinanceRepoIface
	groupRepo    repositories.GroupRepo
	pinwallRepo  repositories.CalendarPinwallRepo
	listRepo     repositories.CalendarListRepo
	external     ExternalEventSource
}

// ExternalEventSource supplies what a household may see of its members'
// synced calendars (ExternalCalendarService).
type ExternalEventSource interface {
	HouseholdEvents(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.CalendarEvent, error)
}

// CalendarOptions selects optional parts of the calendar.
type CalendarOptions struct {
	// IncludeExternal adds members' synced calendar events. Only for
	// interactive sessions of clients that know the external_event type.
	IncludeExternal bool
}

// SetExternalEvents enables external events (GetCalendarWithOptions).
func (s *CalendarService) SetExternalEvents(src ExternalEventSource) { s.external = src }

func NewCalendarService(
	mealPlanRepo repositories.MealPlanRepoIface,
	recipeRepo repositories.RecipeRepoIface,
	choreRepo repositories.ChoreRepo,
	financeRepo repositories.FinanceRepoIface,
	groupRepo repositories.GroupRepo,
	pinwallRepo repositories.CalendarPinwallRepo,
	listRepo repositories.CalendarListRepo,
) *CalendarService {
	return &CalendarService{
		mealPlanRepo: mealPlanRepo,
		recipeRepo:   recipeRepo,
		choreRepo:    choreRepo,
		financeRepo:  financeRepo,
		groupRepo:    groupRepo,
		pinwallRepo:  pinwallRepo,
		listRepo:     listRepo,
	}
}

func (s *CalendarService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	// Previously checked member == nil (unreachable when err == nil); now uses
	// canonical fail-closed helper (authorized behavior change per reviewer ruling).
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

// CalendarRange is the stretch of time a calendar read covers: the reader's
// days, so an event near midnight lands in the week its reader sees it in.
type CalendarRange struct {
	// Start and End bound the timestamped events, half-open.
	Start, End time.Time
	// FirstDay and LastDay (UTC midnights) bound the dated ones, meal plans,
	// both included.
	FirstDay, LastDay time.Time
}

// MaxCalendarSpan is the longest stretch one calendar read may cover.
const MaxCalendarSpan = 366 * 24 * time.Hour

// InstantRange is [start, end): the reader's local midnights, sent with their
// UTC offset. The days are the reader's calendar days at those offsets.
func InstantRange(start, end time.Time) CalendarRange {
	last := end.Add(-time.Nanosecond)
	return CalendarRange{
		Start: start, End: end,
		FirstDay: time.Date(start.Year(), start.Month(), start.Day(), 0, 0, 0, 0, time.UTC),
		LastDay:  time.Date(last.Year(), last.Month(), last.Day(), 0, 0, 0, 0, time.UTC),
	}
}

// DayRange is firstDay through lastDay (both included) of the household's
// calendar, for clients that send bare dates.
func (s *CalendarService) DayRange(ctx context.Context, groupID uuid.UUID, firstDay, lastDay time.Time) (CalendarRange, error) {
	zone, err := s.groupRepo.HouseholdTimeZone(ctx, groupID)
	if err != nil {
		return CalendarRange{}, err
	}
	loc := householdtime.Location(zone)
	return CalendarRange{
		Start:    householdtime.Date(firstDay.Year(), firstDay.Month(), firstDay.Day(), 0, 0, 0, 0, loc),
		End:      householdtime.Date(lastDay.Year(), lastDay.Month(), lastDay.Day()+1, 0, 0, 0, 0, loc),
		FirstDay: time.Date(firstDay.Year(), firstDay.Month(), firstDay.Day(), 0, 0, 0, 0, time.UTC),
		LastDay:  time.Date(lastDay.Year(), lastDay.Month(), lastDay.Day(), 0, 0, 0, 0, time.UTC),
	}, nil
}

func (rng CalendarRange) validate() error {
	if !rng.End.After(rng.Start) {
		return &api.ValidationError{Field: "to", Message: "to must be after from"}
	}
	if rng.End.Sub(rng.Start) > MaxCalendarSpan {
		return &api.ValidationError{Field: "to", Message: "the range can cover at most 366 days"}
	}
	return nil
}

// GetCalendarWithOptions is GetCalendar plus the optional parts.
func (s *CalendarService) GetCalendarWithOptions(ctx context.Context, user *models.User, groupID uuid.UUID, rng CalendarRange, opts CalendarOptions) ([]models.CalendarEvent, error) {
	if !opts.IncludeExternal || s.external == nil {
		return s.GetCalendar(ctx, user, groupID, rng)
	}
	if err := rng.validate(); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	// Members' calendars are read beside the household's own events rather
	// than after them.
	var events, external []models.CalendarEvent
	err := trip.Together(ctx, func(ctx context.Context) (err error) {
		events, err = s.householdEvents(ctx, user, groupID, rng)
		return err
	}, func(ctx context.Context) (err error) {
		external, err = s.external.HouseholdEvents(ctx, groupID, rng.Start, rng.End)
		return err
	})
	if err != nil {
		return nil, err
	}
	return append(events, external...), nil
}

// GetCalendar returns calendar events for a group in a range. It never
// includes members' synced calendars (the iCal export uses it).
func (s *CalendarService) GetCalendar(ctx context.Context, user *models.User, groupID uuid.UUID, rng CalendarRange) ([]models.CalendarEvent, error) {
	if err := rng.validate(); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.householdEvents(ctx, user, groupID, rng)
}

// householdEvents is GetCalendar once membership is checked. Meal plans are
// dated (FirstDay..LastDay); the timestamped sources read the half-open
// [Start, End), and chores, whose query includes its bound, stop just before
// End.
func (s *CalendarService) householdEvents(ctx context.Context, user *models.User, groupID uuid.UUID, rng CalendarRange) ([]models.CalendarEvent, error) {
	from, end := rng.Start, rng.End
	var (
		plans        []models.MealPlan
		recipeTitles map[uuid.UUID]*models.Recipe
		assignments  []models.ChoreAssignment
		recurring    []models.RecurringExpense
		pinwallPosts []models.PinwallPost
		listsDue     []models.List
		expenses     []models.Expense
		cleaning     *repositories.Cleaning
	)
	plan, _ := s.choreRepo.(cleaningStore)
	err := trip.Together(ctx, func(ctx context.Context) (err error) {
		if plan != nil {
			cleaning, err = plan.WholeCleaning(ctx, groupID)
		}
		return err
	}, func(ctx context.Context) error {
		var err error
		plans, err = s.mealPlanRepo.ListMealPlansByGroup(ctx, groupID, rng.FirstDay, rng.LastDay)
		return err
	}, func(ctx context.Context) error {
		// A plan is the household's; its recipe title shows only to a
		// reader who may open the recipe.
		var err error
		recipeTitles, err = s.recipeRepo.GetReadableRecipesOfMeals(ctx, user.ID, groupID, rng.FirstDay, rng.LastDay)
		return err
	}, func(ctx context.Context) error {
		var err error
		assignments, err = s.choreRepo.ListDueAssignmentsByGroup(ctx, groupID, from, end.Add(-time.Microsecond))
		return err
	}, func(ctx context.Context) error {
		var err error
		recurring, err = s.financeRepo.ListRecurringExpensesByDateRange(ctx, groupID, from, end)
		return err
	}, func(ctx context.Context) error {
		var err error
		pinwallPosts, err = s.pinwallRepo.ListPostsByGroupAndRemindAtRange(ctx, groupID, from, end)
		return err
	}, func(ctx context.Context) error {
		var err error
		expenses, err = s.financeRepo.ListExpensesByDateRange(ctx, groupID, from, end)
		return err
	}, func(ctx context.Context) error {
		var err error
		listsDue, err = s.listRepo.ListListsByGroupAndRemindAtRange(ctx, groupID, from, end)
		return err
	})
	if err != nil {
		return nil, err
	}

	events := make([]models.CalendarEvent, 0,
		len(plans)+len(assignments)+len(recurring)+len(pinwallPosts)+len(listsDue)+len(expenses))

	// Meal plans
	language := theirs(ctx, user).Language
	for i := range plans {
		p := &plans[i]
		// A recipe the reader may not read (a housemate's private one) leaves
		// no title: the app names the meal by its slot and the export by the
		// reader's word for a meal, each in the reader's language. Leftovers
		// and eating out are named by mealTitle.
		recipeTitle := ""
		if p.RecipeID != nil {
			if recipe := recipeTitles[*p.RecipeID]; recipe != nil {
				recipeTitle = recipe.Title
			}
		}
		title := mealTitle(p, recipeTitle, language)
		events = append(events, models.CalendarEvent{
			ID:      p.ID.String(),
			Type:    models.EventTypeMealPlan,
			Title:   title,
			Date:    p.Date,
			GroupID: p.GroupID,
			MealPlan: &models.CalendarMealPlan{
				MealPlanID: p.ID,
				Slot:       p.Slot,
				Kind:       p.Kind,
				RecipeID:   p.RecipeID,
				Note:       p.Note,
				Servings:   p.Servings,
				CookUserID: p.CookUserID,
			},
		})
	}

	// Chores
	for _, a := range assignments {
		title := a.ChoreName
		if title == "" {
			continue
		}
		events = append(events, models.CalendarEvent{
			ID:      a.ID.String(),
			Type:    models.EventTypeChore,
			Title:   title,
			Date:    *a.DueDate,
			GroupID: groupID,
			Chore: &models.CalendarChore{
				ChoreID:      a.ChoreID,
				AssignmentID: a.ID,
				UserID:       a.UserID,
				Status:       a.Status,
			},
		})
	}

	// The reader's own areas of the cleaning plan, a line where their week
	// begins (plans/076). A housemate's would be nothing to do and nothing to
	// plan around.
	if cleaning != nil {
		for _, w := range cleaning.WeeksOf(user.ID, from, end) {
			status := "pending"
			if w.Done {
				status = "completed"
			}
			events = append(events, models.CalendarEvent{
				ID:      w.Turn.String(),
				Type:    models.EventTypeChore,
				Title:   strings.Join(w.Names, ", "),
				Date:    w.Starts,
				GroupID: groupID,
				Chore: &models.CalendarChore{
					ChoreID: w.Area, AssignmentID: w.Turn, UserID: user.ID, Status: status, CleaningPlanID: &cleaning.Plan.ID,
				},
			})
		}
	}

	// Recurring expenses
	for _, re := range recurring {
		events = append(events, models.CalendarEvent{
			ID:      re.ID.String(),
			Type:    models.EventTypeRecurringExpense,
			Title:   re.Description,
			Date:    re.NextDue,
			GroupID: re.GroupID,
			RecurringExpense: &models.CalendarRecurringExpense{
				RecurringExpenseID: re.ID,
				PayerID:            re.PayerID,
				Amount:             re.Amount,
				Currency:           re.Currency,
				Frequency:          re.Frequency,
			},
		})
	}

	// Pinwall reminders
	for _, p := range pinwallPosts {
		if p.RemindAt == nil {
			continue
		}
		title := reminderTitle(p.Content)
		events = append(events, models.CalendarEvent{
			ID:      "pinwall_" + p.ID.String(),
			Type:    models.EventTypePinwallReminder,
			Title:   title,
			Date:    *p.RemindAt,
			GroupID: p.GroupID,
			PinwallReminder: &models.CalendarPinwallReminder{
				PostID:  p.ID,
				UserID:  p.UserID,
				Content: p.Content,
				Sent:    p.ReminderSentAt != nil,
			},
		})
	}

	// List reminders
	for _, l := range listsDue {
		if l.RemindAt == nil {
			continue
		}
		events = append(events, models.CalendarEvent{
			ID:      "list_reminder_" + l.ID.String(),
			Type:    models.EventTypeListReminder,
			Title:   l.Name,
			Date:    *l.RemindAt,
			GroupID: l.GroupID,
			ListReminder: &models.CalendarListReminder{
				ListID:   l.ID,
				ListName: l.Name,
				ListType: l.Type,
				Sent:     l.ReminderSentAt != nil,
			},
		})
	}

	// One-time expenses
	for _, e := range expenses {
		events = append(events, models.CalendarEvent{
			ID:      "expense_" + e.ID.String(),
			Type:    models.EventTypeExpense,
			Title:   e.Description,
			Date:    e.Date,
			GroupID: e.GroupID,
			Expense: &models.CalendarExpense{
				ExpenseID: e.ID,
				PayerID:   e.PayerID,
				Amount:    e.Amount,
				Currency:  e.Currency,
				Category:  e.Category,
			},
		})
	}

	return events, nil
}

// reminderTitle is a pinwall note as a calendar title: its first 80
// characters (not bytes, which could cut a letter in two).
func reminderTitle(content string) string {
	runes := []rune(content)
	if len(runes) <= 80 {
		return content
	}
	return string(runes[:80]) + "…"
}
