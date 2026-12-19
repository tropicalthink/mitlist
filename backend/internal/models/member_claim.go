package models

import (
	"time"

	"github.com/google/uuid"
)

// MemberClaim is a "That was me" (plans/071, D-83): ClaimerID says the guest
// GuestID was them. Open while EndedAt is nil; Outcome says how it ended.
type MemberClaim struct {
	ID        uuid.UUID
	GroupID   uuid.UUID
	GuestID   uuid.UUID
	ClaimerID uuid.UUID
	CreatedAt time.Time
	EndedAt   *time.Time
	Outcome   string
	EndedBy   *uuid.UUID
}

// How a claim ended (member_claims.outcome).
const (
	ClaimMerged    = "merged"
	ClaimRefused   = "refused"
	ClaimWithdrawn = "withdrawn"
	ClaimReturned  = "returned"
	ClaimLapsed    = "lapsed"
)

// Feed kinds of a claim (household_changes.kind, include=household): someone
// said a guest was them, and the two became one.
const (
	HouseholdChangeMemberClaimed = "member_claimed"
	HouseholdChangeMemberMerged  = "member_merged"
)

// MemberClaimView is an open claim as GET /groups/{id}/claims sends it, with
// what the reader may do about it.
type MemberClaimView struct {
	GuestID   uuid.UUID `json:"guest_id"`
	ClaimerID uuid.UUID `json:"claimer_id"`
	CreatedAt time.Time `json:"created_at"`
	// CompletesAt is when it completes on its own: in a household of only
	// the two, 24 hours after it was made. Absent while it waits for a
	// housemate.
	CompletesAt *time.Time `json:"completes_at,omitempty"`
	// LapsesAt is when it ends unanswered.
	LapsesAt    time.Time `json:"lapses_at"`
	CanConfirm  bool      `json:"can_confirm"`
	CanRefuse   bool      `json:"can_refuse"`
	CanWithdraw bool      `json:"can_withdraw"`
}

// MemberClaims is GET /groups/{id}/claims: the open claims, and the guests the
// reader may say were them.
type MemberClaims struct {
	Claims    []MemberClaimView `json:"claims"`
	Claimable []uuid.UUID       `json:"claimable"`
}

// MemberClaimPreview is what a merge would move (GET
// /groups/{id}/members/{guest}/claim): counts, the guest's balance in the
// household's currency (positive: the household owes them; negative: they
// owe), and the move-in date the claimer would keep.
type MemberClaimPreview struct {
	GuestID     uuid.UUID  `json:"guest_id"`
	ClaimerID   uuid.UUID  `json:"claimer_id"`
	Items       int        `json:"items"`
	Expenses    int        `json:"expenses"`
	ChoreTurns  int        `json:"chore_turns"`
	Recipes     int        `json:"recipes"`
	Notes       int        `json:"notes"`
	Balance     int64      `json:"balance"`
	Currency    string     `json:"currency"`
	MovedInAt   time.Time  `json:"moved_in_at"`
	CompletesAt *time.Time `json:"completes_at,omitempty"`
}
