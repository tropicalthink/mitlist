package models

import (
	"time"

	"github.com/google/uuid"
)

// Group represents a household or team group.
type Group struct {
	ID          uuid.UUID `json:"id"`
	Name        string    `json:"name"`
	Description *string   `json:"description,omitempty"`
	Currency    string    `json:"currency"`
	ChoreZones  []string  `json:"chore_zones"`
	// TimeZone is the IANA zone the household's days are counted in (due
	// dates, recurring expense days, the weekly summary): the one chosen,
	// else the one most members' devices report, else UTC.
	TimeZone string `json:"time_zone"`
	// MemberCount is the number of active members. Only the reads a member
	// makes of their own households fill it (GET /groups, GET /groups/{id});
	// nil elsewhere, and then omitted rather than sent as 0.
	MemberCount *int      `json:"member_count,omitempty"`
	CreatedBy   uuid.UUID `json:"created_by"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
}

// GroupMembership links a user to a group with a role.
type GroupMembership struct {
	ID       uuid.UUID `json:"id"`
	GroupID  uuid.UUID `json:"group_id"`
	UserID   uuid.UUID `json:"user_id"`
	Role     string    `json:"role"`
	JoinedAt time.Time `json:"joined_at"`
	// LeftAt is set when the member was removed or left. The row is kept so
	// their expenses, chores and posts still resolve to a name; a rejoin
	// clears it again.
	LeftAt *time.Time `json:"left_at,omitempty"`
}

// MemberEmail is where a member's notification email goes and the app
// language it is written in (users.language; empty when the app never
// reported one).
type MemberEmail struct {
	Email    string
	Language string
}

// GroupMemberProfile is a membership enriched with display information.
type GroupMemberProfile struct {
	UserID      uuid.UUID `json:"user_id"`
	DisplayName string    `json:"display_name"`
	Role        string    `json:"role"`
	// Supporter is true when this member bought the supporter pack; the
	// client renders a badge housemates can see.
	Supporter bool `json:"supporter"`
	// LeftAt is set for former members. They are listed so history keeps its
	// names; clients must not offer them for new assignments or splits.
	LeftAt *time.Time `json:"left_at,omitempty"`
	// LeavesOn is a temporary member's last day in the household
	// (YYYY-MM-DD, D-62); omitted for someone staying. Once that day is over
	// the membership ends the way leaving does.
	LeavesOn *string `json:"leaves_on,omitempty"`

	// The fields below are D-82's (plans/070): a household without an admin,
	// where who moved in first decides.

	// FirstJoinedAt is when the member first moved in: a rejoin keeps it.
	// Members are ranked by it, ties by user id.
	FirstJoinedAt time.Time `json:"first_joined_at"`
	// LastSeenAt is when a guest account last used the app (guests only).
	LastSeenAt *time.Time `json:"last_seen_at,omitempty"`
	// IsGuest is read for LastSeenAt; not sent.
	IsGuest bool `json:"-"`
	// LeaveRequestedBy is set when LeavesOn is a "Moved out" a housemate
	// asked, not a day the member chose: they may answer "I still live here".
	LeaveRequestedBy *uuid.UUID `json:"leave_requested_by,omitempty"`
	// AskQuietUntil is set while nobody may ask "Moved out" about this member
	// again (30 days after they answered "I still live here"), worked out
	// from LeaveContestedAt.
	AskQuietUntil    *time.Time `json:"ask_quiet_until,omitempty"`
	LeaveContestedAt *time.Time `json:"-"`
	// RemovedBy is who removed a former member (absent when they left or
	// their stay ended).
	RemovedBy *uuid.UUID `json:"removed_by,omitempty"`
	// MergedInto is the member a former guest turned out to be ("That was
	// me", D-83); not sent.
	MergedInto *uuid.UUID `json:"-"`
	// What the reader of the member list may do about this member.
	CanRemove      bool `json:"can_remove"`
	CanAskMovedOut bool `json:"can_ask_moved_out"`
	// CanRestore: the reader may undo this former member's removal (24 h).
	CanRestore bool `json:"can_restore,omitempty"`
}

// MemberStanding is an active member's place in the household (D-82): when
// they moved in, whether they are a guest nobody has seen for a while, and
// any "Moved out" asked about them.
type MemberStanding struct {
	UserID    uuid.UUID
	MovedInAt time.Time
	IsGuest   bool
	// LastSeenAt is a guest's last use of the app; nil for an account.
	LastSeenAt       *time.Time
	LeavesOn         *time.Time
	LeaveRequestedBy *uuid.UUID
	LeaveRequestedAt *time.Time
	LeaveContestedAt *time.Time
}

// PastMembership is a former member's ended membership.
type PastMembership struct {
	ID        uuid.UUID
	GroupID   uuid.UUID
	UserID    uuid.UUID
	MovedInAt time.Time
	LeftAt    time.Time
	// RemovedBy is who removed them; nil when they left or their stay ended.
	RemovedBy *uuid.UUID
}

// HouseholdChange is a change to the household itself, for the feed
// (household_changes, include=household): who did it (ActorID), to whom
// (TargetUserID), and the kind's own Title, Detail and DueOn.
type HouseholdChange struct {
	GroupID      uuid.UUID
	Kind         string
	ActorID      uuid.UUID
	TargetUserID *uuid.UUID
	Title        string
	Detail       string
	DueOn        *time.Time
}

// Household change kinds (household_changes.kind). Each is a feed type of
// the same name.
const (
	HouseholdChangeMemberRemoved     = "member_removed"
	HouseholdChangeMemberRestored    = "member_restored"
	HouseholdChangeMovedOutAsked     = "moved_out_asked"
	HouseholdChangeStillLivesHere    = "still_lives_here"
	HouseholdChangeMovedOutWithdrawn = "moved_out_withdrawn"
	HouseholdChangeHouseholdEdited   = "household_edited"
	HouseholdChangeSectionEdited     = "section_edited"
	// HouseholdChangeMemberAway: a member set time away (chores' away
	// mode). Detail is the first day, DueOn the last (plans/072 ripples).
	HouseholdChangeMemberAway = "member_away"
	// The cleaning plan (plans/076) was started, changed or stopped, or two
	// people changed places in the week that starts on DueOn (with the actor,
	// TargetUserID).
	HouseholdChangeCleaningStarted = "cleaning_plan_started"
	HouseholdChangeCleaningChanged = "cleaning_plan_changed"
	HouseholdChangeCleaningStopped = "cleaning_plan_stopped"
	HouseholdChangeCleaningSwapped = "cleaning_plan_swapped"
)

// FormerHousehold is a household someone used to live in and still has
// money in (D-82): they keep reading their expenses and payments there.
type FormerHousehold struct {
	GroupID  uuid.UUID `json:"group_id"`
	Name     string    `json:"name"`
	Currency string    `json:"currency"`
	LeftAt   time.Time `json:"left_at"`
	// People are those they have money with there, with their names.
	People []MoneyPerson `json:"people"`
}

// MoneyPerson names someone in a former member's money.
type MoneyPerson struct {
	UserID      uuid.UUID `json:"user_id"`
	DisplayName string    `json:"display_name"`
}

// GroupInvite stores an invite code for joining a group. A code admits anyone
// who presents it until it expires; accepting does not consume it, so one
// link can bring in a whole household.
type GroupInvite struct {
	ID        uuid.UUID `json:"id"`
	GroupID   uuid.UUID `json:"group_id"`
	Code      string    `json:"code"`
	ExpiresAt time.Time `json:"expires_at"`
	// CreatedBy is the member who minted the code; nil for codes made before
	// it was recorded (migration 000079) or whose inviter was deleted.
	CreatedBy *uuid.UUID `json:"created_by,omitempty"`
	// SpokenCode is the invite's short code to say out loud (4 characters
	// of the invite alphabet, D-79), which works until SpokenExpiresAt (48
	// hours, or the invite's own end if sooner). Nil for invites made before
	// spoken codes (migration 000123); an app that gets none shows Code.
	SpokenCode      *string    `json:"spoken_code,omitempty"`
	SpokenExpiresAt *time.Time `json:"spoken_expires_at,omitempty"`
}

// Invite preview statuses. A preview tells the recipient what accepting
// would do before they commit.
const (
	InviteStatusValid         = "valid"
	InviteStatusExpired       = "expired"
	InviteStatusAlreadyMember = "already_member"
)

// InvitePreview is what a recipient sees on the accept/decline page: which
// household the code opens, how big it is, and whether it can still be used.
type InvitePreview struct {
	Code        string    `json:"code"`
	GroupID     uuid.UUID `json:"group_id"`
	GroupName   string    `json:"group_name"`
	MemberCount int       `json:"member_count"`
	ExpiresAt   time.Time `json:"expires_at"`
	Status      string    `json:"status"`
}

// PublicInvitePreview is what anyone holding an invite code sees before they
// have an account: "Sam invited you to Flat 3B" (plans/048 stage 7). The code
// is the capability, so it carries only what the welcome screen shows: no
// ids, no emails, not even the code. InviterName is a first name, omitted
// when the inviter is unknown or no longer in the household. Status is valid
// or expired (a signed-out visitor cannot already be a member).
type PublicInvitePreview struct {
	HouseholdName string  `json:"household_name"`
	InviterName   *string `json:"inviter_name,omitempty"`
	MemberCount   int     `json:"member_count"`
	Status        string  `json:"status"`
}

// PendingClaim stores a claim code that can be used to join a group.
type PendingClaim struct {
	ID        uuid.UUID  `json:"id"`
	GroupID   uuid.UUID  `json:"group_id"`
	Code      string     `json:"code"`
	ExpiresAt time.Time  `json:"expires_at"`
	ClaimedBy *uuid.UUID `json:"claimed_by,omitempty"`
	ClaimedAt *time.Time `json:"claimed_at,omitempty"`
}
