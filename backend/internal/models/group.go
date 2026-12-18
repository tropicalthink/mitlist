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
