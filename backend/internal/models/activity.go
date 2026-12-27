package models

import (
	"encoding/base64"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
)

// ActivityType identifies the kind of household activity.
type ActivityType string

const (
	ActivityTypeListItemAdded   ActivityType = "list_item_added"
	ActivityTypeExpenseCreated  ActivityType = "expense_created"
	ActivityTypeChoreCompleted  ActivityType = "chore_completed"
	ActivityTypeMealPlanCreated ActivityType = "meal_plan_created"
	ActivityTypeRecipeAdded     ActivityType = "recipe_added"
	// ActivityTypeMemberJoined is someone joining the household (plans/048
	// stage 7). Title is the joiner's first name, EntityType "member" and
	// EntityId their user id.
	ActivityTypeMemberJoined ActivityType = "member_joined"
	// ActivityTypeExpenseEdited is a change to an expense (D-22). Title is the
	// expense's description now, UserID the editor, EntityType "expense", and
	// Change says what changed.
	ActivityTypeExpenseEdited ActivityType = "expense_edited"
	// ActivityTypeMemberLeft is someone leaving or being removed (D-55), at
	// the time they went. Shaped like member_joined. Sent only to a reader
	// that asks for it (GET /activity?include=member_left): older apps print
	// an unknown type as it is.
	ActivityTypeMemberLeft ActivityType = "member_left"

	// The kinds below (plans/069) are sent only to a reader that asks for
	// them with GET /activity?include= (the token in brackets), as
	// member_left is: older apps print an unknown type as it is.

	// ActivityTypeExpenseDeleted is an expense someone deleted [expense_deleted].
	// Title is its description, UserID who deleted it, Amount and Currency
	// what it was. The expense's own expense_created line stays in the feed.
	ActivityTypeExpenseDeleted ActivityType = "expense_deleted"
	// ActivityTypeSettlementSent is a payment between two members, recorded
	// by either of them [settlements]: UserID paid TargetUserID Amount.
	ActivityTypeSettlementSent ActivityType = "settlement_sent"
	// ActivityTypeSettlementConfirmed and ActivityTypeSettlementDeclined are
	// the other side's answer to a payment [settlements]: UserID answered,
	// TargetUserID is the other side, Context says which way the money went
	// ("from": TargetUserID paid UserID; "to": UserID paid TargetUserID).
	ActivityTypeSettlementConfirmed ActivityType = "settlement_confirmed"
	ActivityTypeSettlementDeclined  ActivityType = "settlement_declined"
	// ActivityTypeListItemChecked is an item ticked off [list_item_checked],
	// shaped like list_item_added: UserID ticked it, Context is the list.
	ActivityTypeListItemChecked ActivityType = "list_item_checked"
	// ActivityTypeChoreSkipped, ActivityTypeChoreRescheduled and
	// ActivityTypeChoreHandedOn are a chore turn skipped, moved to DueAt, or
	// handed to TargetUserID by UserID [chore_turns]. Title is the chore.
	ActivityTypeChoreSkipped     ActivityType = "chore_skipped"
	ActivityTypeChoreRescheduled ActivityType = "chore_rescheduled"
	ActivityTypeChoreHandedOn    ActivityType = "chore_handed_on"
	// ActivityTypePinwallPost is a note pinned to the household's board
	// [pinwall_post_created]. Title is the start of its text (empty for a
	// photo-only note).
	ActivityTypePinwallPost ActivityType = "pinwall_post_created"

	// The household's own changes [household] (D-82, household_changes).
	// UserID did it; for the member kinds TargetUserID is the member (Title
	// their first name, EntityType "member").
	// ActivityTypeMemberRemoved: UserID removed TargetUserID. Their
	// member_left line is left out for a reader who asks for household.
	ActivityTypeMemberRemoved ActivityType = "member_removed"
	// ActivityTypeMemberRestored: UserID undid TargetUserID's removal.
	ActivityTypeMemberRestored ActivityType = "member_restored"
	// ActivityTypeMovedOutAsked: UserID said TargetUserID moved out; DueAt is
	// their last day.
	ActivityTypeMovedOutAsked ActivityType = "moved_out_asked"
	// ActivityTypeStillLivesHere: UserID (= TargetUserID) said they still
	// live here.
	ActivityTypeStillLivesHere ActivityType = "still_lives_here"
	// ActivityTypeMovedOutWithdrawn: UserID took back their "Moved out"
	// about TargetUserID.
	ActivityTypeMovedOutWithdrawn ActivityType = "moved_out_withdrawn"
	// ActivityTypeHouseholdEdited: UserID changed the household; Title is its
	// name now, Context the fields changed, comma-separated (name,
	// description, currency, time_zone). EntityType "group".
	ActivityTypeHouseholdEdited ActivityType = "household_edited"
	// ActivityTypeSectionEdited: UserID changed the section named Title;
	// Context says how (created, renamed, deleted, members). EntityType
	// "section".
	ActivityTypeSectionEdited ActivityType = "section_edited"
	// "That was me" (plans/071, D-83): someone said a guest was them, and
	// the guest became them. Only with include=member_merge.
	ActivityTypeMemberClaimed ActivityType = "member_claimed"
	ActivityTypeMemberMerged  ActivityType = "member_merged"
	// ActivityTypeMemberAway: UserID (= TargetUserID) is away from the date
	// in Context (YYYY-MM-DD) to DueAt, both included (plans/072 ripples).
	// Only with include=member_away.
	ActivityTypeMemberAway ActivityType = "member_away"
	// The household's cleaning plan (plans/076) [cleaning_plan]: UserID made it,
	// changed it, stopped it, or had two people change places for a week
	// (DueAt its first day, TargetUserID the other one). Only with include=cleaning_plan.
	ActivityTypeCleaningStarted ActivityType = "cleaning_plan_started"
	ActivityTypeCleaningChanged ActivityType = "cleaning_plan_changed"
	ActivityTypeCleaningStopped ActivityType = "cleaning_plan_stopped"
	ActivityTypeCleaningSwapped ActivityType = "cleaning_plan_swapped"
)

// IsMoney reports whether the line is about the household's money, which a
// connection without the finance right does not get. A new kind that carries
// an amount belongs here.
func (t ActivityType) IsMoney() bool {
	switch t {
	case ActivityTypeExpenseCreated, ActivityTypeExpenseEdited, ActivityTypeExpenseDeleted,
		ActivityTypeSettlementSent, ActivityTypeSettlementConfirmed, ActivityTypeSettlementDeclined:
		return true
	}
	return false
}

// The include tokens of GET /activity and GET /groups/{id}/home: each asks
// for kinds an older app would print raw, or (grouped) for runs of the same
// thing merged into one line.
const (
	ActivityIncludeMemberLeft     = "member_left"
	ActivityIncludeExpenseDeleted = "expense_deleted"
	ActivityIncludeSettlements    = "settlements"
	ActivityIncludeListChecks     = "list_item_checked"
	ActivityIncludeChoreTurns     = "chore_turns"
	ActivityIncludePinwall        = "pinwall_post_created"
	ActivityIncludeGrouped        = "grouped"
	ActivityIncludeHousehold      = "household"
	ActivityIncludeMemberMerge    = "member_merge"
	// ActivityIncludeAway adds member_away to Household's (plans/072).
	ActivityIncludeAway = "member_away"
	// ActivityIncludeCleaning adds the cleaning plan's news (plans/076).
	ActivityIncludeCleaning = "cleaning_plan"
	// ActivityIncludeHouseholdOnly keeps the feed to the household's own
	// news: joins, and what member_left and household ask for. The app's
	// ripples (plans/072) read it without paging past every list add.
	ActivityIncludeHouseholdOnly = "household_only"
)

// ActivityKinds are the optional kinds a feed read includes.
type ActivityKinds struct {
	MemberLeft     bool
	ExpenseDeleted bool
	Settlements    bool
	ListChecks     bool
	ChoreTurns     bool
	Pinwall        bool
	Household      bool
	// MemberMerge adds member_claimed and member_merged to Household's.
	MemberMerge bool
	// Away adds member_away to Household's.
	Away bool
	// Cleaning adds the cleaning plan's news.
	Cleaning bool
	// HouseholdOnly leaves out every source but joins, member_left and
	// household.
	HouseholdOnly bool
}

// ActivityQuery is one read of a household's feed: at most Limit events,
// those after Before in feed order (newest first) when it is set.
type ActivityQuery struct {
	Limit  int
	Before *ActivityCursor
	Kinds  ActivityKinds
}

// ActivityCursor is a place in the feed's order: created_at descending,
// then type, then id.
type ActivityCursor struct {
	At   time.Time
	Type ActivityType
	ID   string
}

// CursorOf is the place of [e] in the feed.
func CursorOf(e ActivityEvent) ActivityCursor {
	return ActivityCursor{At: e.CreatedAt, Type: e.Type, ID: e.ID}
}

// String is the cursor as the API sends it (GET /activity's next_before).
func (c ActivityCursor) String() string {
	raw := c.At.UTC().Format(time.RFC3339Nano) + "|" + string(c.Type) + "|" + c.ID
	return base64.RawURLEncoding.EncodeToString([]byte(raw))
}

// ParseActivityCursor reads a cursor written by [ActivityCursor.String].
func ParseActivityCursor(s string) (ActivityCursor, error) {
	raw, err := base64.RawURLEncoding.DecodeString(s)
	if err != nil {
		return ActivityCursor{}, fmt.Errorf("activity cursor: %w", err)
	}
	parts := strings.SplitN(string(raw), "|", 3)
	if len(parts) != 3 || parts[1] == "" || parts[2] == "" {
		return ActivityCursor{}, fmt.Errorf("activity cursor: malformed")
	}
	at, err := time.Parse(time.RFC3339Nano, parts[0])
	if err != nil {
		return ActivityCursor{}, fmt.Errorf("activity cursor: %w", err)
	}
	return ActivityCursor{At: at, Type: ActivityType(parts[1]), ID: parts[2]}, nil
}

// ActivityIncludes reads the include tokens of a feed request.
type ActivityIncludes struct {
	Kinds   ActivityKinds
	Grouped bool
}

// ParseActivityIncludes reads a comma-separated include parameter; unknown
// tokens are ignored (another section's, such as "entries" on /home).
func ParseActivityIncludes(include string) ActivityIncludes {
	var in ActivityIncludes
	for _, token := range strings.Split(include, ",") {
		switch strings.TrimSpace(token) {
		case ActivityIncludeMemberLeft:
			in.Kinds.MemberLeft = true
		case ActivityIncludeExpenseDeleted:
			in.Kinds.ExpenseDeleted = true
		case ActivityIncludeSettlements:
			in.Kinds.Settlements = true
		case ActivityIncludeListChecks:
			in.Kinds.ListChecks = true
		case ActivityIncludeChoreTurns:
			in.Kinds.ChoreTurns = true
		case ActivityIncludePinwall:
			in.Kinds.Pinwall = true
		case ActivityIncludeHousehold:
			in.Kinds.Household = true
		case ActivityIncludeMemberMerge:
			in.Kinds.MemberMerge = true
		case ActivityIncludeAway:
			in.Kinds.Away = true
		case ActivityIncludeCleaning:
			in.Kinds.Cleaning = true
		case ActivityIncludeHouseholdOnly:
			in.Kinds.HouseholdOnly = true
		case ActivityIncludeGrouped:
			in.Grouped = true
		}
	}
	if in.Kinds.HouseholdOnly {
		in.Kinds.ExpenseDeleted = false
		in.Kinds.Settlements = false
		in.Kinds.ListChecks = false
		in.Kinds.ChoreTurns = false
		in.Kinds.Pinwall = false
		in.Kinds.Cleaning = false
	}
	return in
}

// ActivityContextRejoined is a member_joined's Context for someone who had
// lived in the household before.
const ActivityContextRejoined = "rejoined"

// ExpenseChange is what one expense edit changed. Changed names the fields
// ("amount", "description", "payer", "date", "category", "notes"); the amounts
// are minor units of Currency, the expense's currency after the edit (an edit
// that changed currency lists "amount" and carries CurrencyBefore).
type ExpenseChange struct {
	Changed        []string `json:"changed"`
	AmountBefore   int64    `json:"amount_before"`
	AmountAfter    int64    `json:"amount_after"`
	Currency       string   `json:"currency"`
	CurrencyBefore string   `json:"currency_before,omitempty"`
}

// ExpenseEdit is one recorded change to an expense, written with the update.
type ExpenseEdit struct {
	ExpenseID uuid.UUID
	GroupID   uuid.UUID
	EditedBy  uuid.UUID
	ExpenseChange
}

// ActivityEvent is a recent household event for the pinwall strip.
type ActivityEvent struct {
	ID         string       `json:"id"`
	Type       ActivityType `json:"type"`
	Title      string       `json:"title,omitempty"`
	CreatedAt  time.Time    `json:"created_at"`
	UserID     *uuid.UUID   `json:"user_id,omitempty"`
	UserName   *string      `json:"user_name,omitempty"`
	GroupID    uuid.UUID    `json:"group_id"`
	EntityType string       `json:"entity_type"`
	EntityId   string       `json:"entity_id"`
	// Context is a secondary label for the event, e.g. the list an item was added to.
	Context *string `json:"context,omitempty"`
	// Change is set on expense_edited events only.
	Change *ExpenseChange `json:"change,omitempty"`
	// Amount (minor units of Currency) is set on expense_deleted and the
	// settlement events.
	Amount   *int64 `json:"amount,omitempty"`
	Currency string `json:"currency,omitempty"`
	// TargetUserID is the other person of a settlement or a handed-on chore
	// turn; TargetUserName their full name.
	TargetUserID   *uuid.UUID `json:"target_user_id,omitempty"`
	TargetUserName *string    `json:"target_user_name,omitempty"`
	// DueAt is the day a rescheduled chore turn moved to.
	DueAt *time.Time `json:"due_at,omitempty"`
	// Count is how many events a grouped line stands for (include=grouped):
	// "Sam added 8 things to Groceries". Absent for a single event.
	Count int `json:"count,omitempty"`
}

// ChoreTurnChange is one chore turn skipped, rescheduled or handed on, for
// the feed (chore_turn_changes).
type ChoreTurnChange struct {
	GroupID        uuid.UUID
	ChoreID        uuid.UUID
	Kind           string // "skipped", "rescheduled", "handed_on"
	ChangedBy      uuid.UUID
	AssigneeBefore *uuid.UUID
	AssigneeAfter  *uuid.UUID
	DueAfter       *time.Time
}

// Chore turn change kinds.
const (
	ChoreTurnSkipped     = "skipped"
	ChoreTurnRescheduled = "rescheduled"
	ChoreTurnHandedOn    = "handed_on"
)
