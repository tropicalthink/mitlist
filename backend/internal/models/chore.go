package models

import (
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
)

// Chore represents a recurring chore within a group.
type Chore struct {
	ID               uuid.UUID   `json:"id"`
	GroupID          uuid.UUID   `json:"group_id"`
	Name             string      `json:"name"`
	Description      *string     `json:"description,omitempty"`
	RotationType     string      `json:"rotation_type"`
	Frequency        string      `json:"frequency"`
	PeriodInterval   int         `json:"period_interval"`
	PeriodConfig     []string    `json:"period_config,omitempty"`
	StartDate        *time.Time  `json:"start_date,omitempty"`
	TrackDateOnly    bool        `json:"track_date_only"`
	Rollover         bool        `json:"rollover"`
	AssignmentType   string      `json:"assignment_type"`
	AssignmentConfig []uuid.UUID `json:"assignment_config,omitempty"`
	IsActive         bool        `json:"is_active"`
	Supplies         []string    `json:"supplies,omitempty"`
	Category         *string     `json:"category,omitempty"`
	// Effort is how big a job the chore is, 1 (quick) to 3 (big); nil when
	// nobody said, counted as choreschedule.DefaultEffort.
	Effort    *int      `json:"effort,omitempty"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`

	// PlanID is the cleaning plan this chore is an area of, and RestsIn the
	// one it went into: it rests, inactive, until that plan stops (plans/076).
	PlanID  *uuid.UUID `json:"cleaning_plan_id,omitempty"`
	RestsIn *uuid.UUID `json:"rests_in_plan,omitempty"`
}

// MemberAway is a member away from home, from StartsOn to EndsOn (the
// household's dates as YYYY-MM-DD, both included).
type MemberAway struct {
	UserID   uuid.UUID `json:"user_id"`
	StartsOn string    `json:"starts_on"`
	EndsOn   string    `json:"ends_on"`

	// Handed counts the turns passed on from the member while away (plans/072,
	// thread 6). Only on the reader's own time away that has ended, sent to a
	// reader that asks with include=ended.
	Handed int `json:"handed,omitempty"`
}

// Why a turn was passed on to its holder (plans/072, thread 6).
const (
	HandedAway    = "away"
	HandedLeaving = "leaving"
	// Its holder gave it to someone, or someone took it over.
	HandedGiven = "given"
	HandedTaken = "taken"
)

// ChoreMark is one time a chore was done: by whom, on which of the
// household's days (YYYY-MM-DD).
type ChoreMark struct {
	By uuid.UUID `json:"by"`
	On string    `json:"on"`
	// ID is the turn that was done, while one can say thanks for it. For is
	// whose it was when somebody else did it, and Thanks who said thanks.
	ID     uuid.UUID   `json:"id,omitzero"`
	For    *uuid.UUID  `json:"for,omitempty"`
	Thanks []uuid.UUID `json:"thanks,omitempty"`
}

// ChorePast is what a household has done about a chore: the times it was
// done, oldest first, the offers about it somebody waved away, and when one
// was last answered.
type ChorePast struct {
	Marks      []choreschedule.Mark
	Declined   []string
	AnsweredAt *time.Time
}

// ChoreRotationState stores the deterministic rotation order for a chore.
type ChoreRotationState struct {
	ID           uuid.UUID   `json:"id"`
	ChoreID      uuid.UUID   `json:"chore_id"`
	MemberOrder  []uuid.UUID `json:"member_order"`
	CurrentIndex int         `json:"current_index"`
}

// ChoreAssignment represents an instance of a chore assigned to a user.
type ChoreAssignment struct {
	ID             uuid.UUID  `json:"id"`
	ChoreID        uuid.UUID  `json:"chore_id"`
	UserID         uuid.UUID  `json:"user_id"`
	Status         string     `json:"status"`
	DueDate        *time.Time `json:"due_date,omitempty"`
	AssignedAt     time.Time  `json:"assigned_at"`
	CompletedAt    *time.Time `json:"completed_at,omitempty"`
	ReminderSentAt *time.Time `json:"reminder_sent_at,omitempty"`
	SkipReason     *string    `json:"skip_reason,omitempty"`
	ChoreName      string     `json:"chore_name,omitempty"`

	// CompletedBy is who did a completed turn: the assignee, or a housemate
	// who covered for them. Absent on turns that are not done.
	CompletedBy *uuid.UUID `json:"completed_by,omitempty"`

	// HandedFrom is who the turn was passed on from and HandedReason why
	// (HandedAway, HandedLeaving); AwayEndsOn is the last day of that time
	// away (the household's date) while it is not over. Plans/072 thread 6:
	// only on GET /chores/current, only to a reader that asks with
	// include=handoffs.
	HandedFrom   *uuid.UUID `json:"handed_from,omitempty"`
	HandedReason *string    `json:"handed_reason,omitempty"`
	AwayEndsOn   *string    `json:"away_ends_on,omitempty"`

	// WeekOn is the first day (YYYY-MM-DD) of the week of a cleaning plan that
	// this turn at an area is for, and SharedWith who has it beside UserID.
	WeekOn     *string     `json:"week_on,omitempty"`
	SharedWith []uuid.UUID `json:"shared_with,omitempty"`
}

// Holds reports whether id is one of those who have the turn.
func (a *ChoreAssignment) Holds(id uuid.UUID) bool {
	return a.UserID == id || slices.Contains(a.SharedWith, id)
}

// ChoreCompletion records the completion of a chore assignment.
type ChoreCompletion struct {
	ID           uuid.UUID `json:"id"`
	AssignmentID uuid.UUID `json:"assignment_id"`
	CompletedBy  uuid.UUID `json:"completed_by"`
	CompletedAt  time.Time `json:"completed_at"`
	Notes        *string   `json:"notes,omitempty"`
}

// CurrentChore is the overview shape used by the chores dashboard.
type CurrentChore struct {
	Chore             Chore            `json:"chore"`
	PendingAssignment *ChoreAssignment `json:"pending_assignment,omitempty"`
	LastAssignment    *ChoreAssignment `json:"last_assignment,omitempty"`
	DueStatus         string           `json:"due_status"`
	AssignedToMe      bool             `json:"assigned_to_me"`

	// NextAssigneeUserID is who the turn passes to after the pending
	// assignment, set only when the rotation is deterministic (sequential
	// types). Lets clients render the rotation as shape: "you → Sam".
	NextAssigneeUserID *uuid.UUID `json:"next_assignee_user_id,omitempty"`

	// Marks are the times it was done in the last weeks, oldest first, and
	// Offer the one change to the household's plan worth offering the reader.
	// Only to a reader that asks with include=plan.
	Marks []ChoreMark          `json:"marks,omitzero"`
	Offer *choreschedule.Offer `json:"offer,omitempty"`
	// Subtasks are the chore's parts, in their order, with the same ask.
	Subtasks []ChorePart `json:"subtasks,omitzero"`
}

// ChorePart is a subtask as a household's plan carries it: what a row shows
// of it, as there may be hundreds. TickedBy and TickedAt as on ChoreSubtask.
type ChorePart struct {
	ID        uuid.UUID  `json:"id"`
	Title     string     `json:"title"`
	Completed bool       `json:"completed,omitempty"`
	TickedBy  *uuid.UUID `json:"ticked_by,omitempty"`
	TickedAt  *time.Time `json:"ticked_at,omitempty"`
}

// ChoreSubtask represents a subtask within a chore.
type ChoreSubtask struct {
	ID        uuid.UUID `json:"id"`
	ChoreID   uuid.UUID `json:"chore_id"`
	Title     string    `json:"title"`
	Completed bool      `json:"completed"`
	Position  int       `json:"position"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`

	// TickedBy ticked it in the turn that is open, at TickedAt; absent while
	// it is not ticked, and for a tick from before the server kept them.
	TickedBy *uuid.UUID `json:"ticked_by,omitempty"`
	TickedAt *time.Time `json:"ticked_at,omitempty"`
}

// SubtaskChanges are the fields a subtask edit sends; nil leaves a field as
// it is. Ticking sends only Completed, a rename only Title.
type SubtaskChanges struct {
	Title     *string
	Completed *bool
	Position  *int

	// By ticks it, at At. Turn, unless nil, is the turn of the chore they were
	// ticking it for, which has to be open still.
	By   uuid.UUID
	At   time.Time
	Turn *uuid.UUID
}

// ChoreStats summarizes tracked execution history for a chore.
type ChoreStats struct {
	TrackedCount          int        `json:"tracked_count"`
	LastTrackedAt         *time.Time `json:"last_tracked_at,omitempty"`
	LastDoneByUserID      *uuid.UUID `json:"last_done_by_user_id,omitempty"`
	AverageFrequencyHours *float64   `json:"average_frequency_hours,omitempty"`
}

// ChoreLoadEntry is one member's completed-chore count over a window, used by
// the "who's carrying the load" fairness view.
type ChoreLoadEntry struct {
	UserID         uuid.UUID `json:"user_id"`
	CompletedCount int       `json:"completed_count"`
	// Points adds up the effort of the chores they did.
	Points int `json:"points"`
}

// ChoreDetails combines editable chore data, assignment context, and history stats.
type ChoreDetails struct {
	Chore             Chore            `json:"chore"`
	PendingAssignment *ChoreAssignment `json:"pending_assignment,omitempty"`
	LastAssignment    *ChoreAssignment `json:"last_assignment,omitempty"`
	Stats             ChoreStats       `json:"stats"`
	DueStatus         string           `json:"due_status"`
	AssignedToMe      bool             `json:"assigned_to_me"`

	// NextAssigneeUserID mirrors CurrentChore's field: who the turn passes to
	// after the pending assignment, set only for deterministic rotations.
	NextAssigneeUserID *uuid.UUID `json:"next_assignee_user_id,omitempty"`
}
