package models

import (
	"encoding/json"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
)

// User represents a registered user in the system.
type User struct {
	ID           uuid.UUID `json:"id"`
	Email        string    `json:"email"`
	PasswordHash string    `json:"-"`
	FirstName    string    `json:"first_name"`
	LastName     string    `json:"last_name"`
	AvatarURL    *string   `json:"avatar_url,omitempty"`
	IsActive     bool      `json:"is_active"`
	IsVerified   bool      `json:"is_verified"`
	IsGuest      bool      `json:"is_guest"`
	// TipsEmailsEnabled is the opt-out for the post-sign-up tips series. On
	// by default; the emails carry an unsubscribe link and the account screen
	// has a switch.
	TipsEmailsEnabled bool `json:"tips_emails_enabled"`
	// Language is the app's UI language as the app last reported it (see
	// validation.SupportedLanguages); server-sent email uses it. Nil until
	// the app reports one.
	Language *string `json:"language,omitempty"`
	// Guest lifecycle timestamps are maintained server-side. They are omitted
	// from the public user JSON; guests are locked after inactivity and retained
	// for a recovery grace period before cleanup.
	GuestLastSeenAt *time.Time `json:"-"`
	GuestLockedAt   *time.Time `json:"-"`
	// LastActiveAt is when a full account last used the app with its own
	// session, recorded at most hourly. It drives the re-engagement check-in
	// email and is never exposed in the user JSON.
	LastActiveAt *time.Time `json:"-"`
	// Households are the ones the user lives in, as read with their session
	// (UserRepository.GetByAccessToken); nil when they were not read.
	Households []uuid.UUID `json:"-"`
	CreatedAt  time.Time   `json:"created_at"`
	UpdatedAt  time.Time   `json:"updated_at"`
}

// MarshalJSON adds has_password: an account a Google or Apple sign-in made
// has none, so the app offers it no "Change password". And has_name: false
// while a guest still carries the placeholder name it was made with (it
// gave none, D-79), so the app asks for a name before housemates see it.
// User JSON is only ever the caller's own account.
func (u User) MarshalJSON() ([]byte, error) {
	type fields User
	return json.Marshal(struct {
		fields
		HasPassword bool `json:"has_password"`
		HasName     bool `json:"has_name"`
	}{fields(u), u.PasswordHash != "", u.HasOwnName()})
}

// HasOwnName reports whether the account carries a name its person gave:
// not empty, and not a guest's generated placeholder.
func (u User) HasOwnName() bool {
	if u.IsGuest && IsPlaceholderGuestName(u.FirstName, u.LastName) {
		return false
	}
	return strings.TrimSpace(u.FirstName) != "" || strings.TrimSpace(u.LastName) != ""
}

// A guest made without a name gets "<adjective> <noun>" from these, so every
// place that names a member (the feed, notifications, balances) has
// something to say until the person gives their own.
var (
	GuestNameAdjectives = []string{
		"Happy", "Clever", "Brave", "Mighty", "Swift", "Bright", "Calm", "Jolly",
	}
	GuestNameNouns = []string{
		"Guest", "Visitor", "Traveler", "Wanderer", "Friend", "Penguin", "Otter", "Fox",
	}
)

// IsPlaceholderGuestName reports whether a name is the one a guest was made
// with: "<adjective> <noun>", or the last name "Guest" on a guest made before
// 2026-12-12.
func IsPlaceholderGuestName(first, last string) bool {
	if last == "Guest" {
		return true
	}
	adjective, noun, ok := strings.Cut(first, " ")
	return last == "" && ok && slices.Contains(GuestNameAdjectives, adjective) && slices.Contains(GuestNameNouns, noun)
}
