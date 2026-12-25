package jobs

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
)

// NotificationDispatcher persists in-app feed rows and sends push for a group audience.
// Implemented by services.NotificationService; defined here to avoid import cycles.
type NotificationDispatcher interface {
	DispatchToGroup(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
	DispatchToUsers(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
}

// ReliableNotificationDispatcher exposes blocking delivery for scheduled work.
// Interactive requests keep using the non-blocking methods above.
type ReliableNotificationDispatcher interface {
	NotificationDispatcher
	DispatchToGroupAndWait(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
	DispatchToUsersAndWait(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
}

// ImmediateNotificationDispatcher bypasses per-actor coalescing. Only the
// activity digest job uses it: it has already waited out the burst and must not
// re-queue the summary it is delivering.
type ImmediateNotificationDispatcher interface {
	DispatchToGroupNow(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
}

// Pusher abstracts push notification delivery.
type Pusher interface {
	SendToUser(userID uuid.UUID, payload string) error
	BroadcastToGroup(groupID uuid.UUID, payload string) error
	BroadcastToGroupExcluding(groupID, excludeUserID uuid.UUID, payload string) error
}

type choreSchedulerRepo interface {
	ListActiveScheduledChores(ctx context.Context) ([]scheduledChore, error)
	GetRotationState(ctx context.Context, choreID uuid.UUID) (*models.ChoreRotationState, error)
	// RotationContext reads who is away on the turn's day and, for "whoever
	// has done least", each member's effort per day home.
	RotationContext(ctx context.Context, groupID uuid.UUID, today time.Time) (*choreschedule.Ledger, error)
	ScheduleChore(ctx context.Context, assignment *models.ChoreAssignment, stateID uuid.UUID, nextIndex int) error
}

type choreReminderRepo interface {
	// ListUnremindedTurns lists pending turns due by cutoff that nobody has
	// been reminded of or is reminding now.
	ListUnremindedTurns(ctx context.Context, cutoff time.Time) ([]choreTurn, error)
	// ClaimTurns marks the turns as being reminded and returns those this
	// run won.
	ClaimTurns(ctx context.Context, ids []uuid.UUID) ([]uuid.UUID, error)
	GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error)
	MarkRemindersSent(ctx context.Context, ids []uuid.UUID, sentAt time.Time) error
}

type recurringExpenseRepo interface {
	ListDueRecurringExpenses(ctx context.Context, now time.Time) ([]dueRecurringExpense, error)
	ProcessRecurringExpense(ctx context.Context, expense *models.Expense, splits []models.Split, reID uuid.UUID, oldNextDue, nextDue time.Time, anchorDay int) error
	// ListHouseholdMembers returns who lives in the household now: the
	// people a split can name.
	ListHouseholdMembers(ctx context.Context, groupID uuid.UUID) ([]householdMember, error)
}

// householdMember is someone living in a household, and since when.
type householdMember struct {
	UserID   uuid.UUID
	JoinedAt time.Time
	Name     string
}

type groupActivity struct {
	GroupID  uuid.UUID
	Count    int
	TimeZone string // the household's, household_time_zone()
	Name     string // the household's name, for the email
}

type weeklySummaryRepo interface {
	ListWeeklyActivity(ctx context.Context, since time.Time) ([]groupActivity, error)
	ListGroupMembers(ctx context.Context, groupID uuid.UUID) ([]uuid.UUID, error)
	GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error)
	// WeekStory is what the household's week comes to (repositories.LoadWeekStory).
	WeekStory(ctx context.Context, groupID uuid.UUID, now time.Time, zone string) (models.WeekStory, error)
}
