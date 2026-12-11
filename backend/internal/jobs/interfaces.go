package jobs

import (
	"context"
	"time"

	"github.com/google/uuid"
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
	// CompletedTurns counts the turns of a chore each member has completed.
	CompletedTurns(ctx context.Context, choreID uuid.UUID) (map[uuid.UUID]int, error)
	ScheduleChore(ctx context.Context, assignment *models.ChoreAssignment, stateID uuid.UUID, nextIndex int) error
}

type choreReminderRepo interface {
	ListUnremindedTurns(ctx context.Context, cutoff time.Time) ([]unremindedTurn, error)
	ClaimReminders(ctx context.Context, ids []uuid.UUID) ([]models.ChoreAssignment, error)
	GetChoreName(ctx context.Context, choreID uuid.UUID) (string, error)
	// GetChoreHousehold is a chore's household and its time zone.
	GetChoreHousehold(ctx context.Context, choreID uuid.UUID) (uuid.UUID, string, error)
	GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error)
	MarkReminderSent(ctx context.Context, assignmentID uuid.UUID, sentAt time.Time) error
}

type recurringExpenseRepo interface {
	ListDueRecurringExpenses(ctx context.Context, now time.Time) ([]dueRecurringExpense, error)
	ProcessRecurringExpense(ctx context.Context, expense *models.Expense, splits []models.Split, reID uuid.UUID, oldNextDue, nextDue time.Time, anchorDay int) error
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
}
