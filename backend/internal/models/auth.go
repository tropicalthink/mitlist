package models

import (
	"time"

	"github.com/google/uuid"
)

// OAuthAccount links a user to an external OAuth provider.
type OAuthAccount struct {
	ID             uuid.UUID `json:"id"`
	UserID         uuid.UUID `json:"user_id"`
	Provider       string    `json:"provider"`
	ProviderUserID string    `json:"provider_user_id"`
}

// PasswordResetToken stores tokens for password reset flows.
type PasswordResetToken struct {
	ID        uuid.UUID  `json:"id"`
	UserID    uuid.UUID  `json:"user_id"`
	Token     string     `json:"token"`
	ExpiresAt time.Time  `json:"expires_at"`
	UsedAt    *time.Time `json:"used_at,omitempty"`
}

// EmailClaim is a request to own an email address, waiting for its emailed
// code. It carries what the claimant chose, so proving the code applies this
// claim and no other: a second claim on the same address has its own code.
// GuestID is set when a guest is upgrading itself; otherwise the proof
// creates a new account.
type EmailClaim struct {
	// ID is the claim's reference: the claimant's app sends it back with a
	// resend or a code, so neither can reach another claim on the address.
	ID           uuid.UUID
	Email        string
	PasswordHash string
	FirstName    string
	LastName     string
	GuestID      *uuid.UUID
}

// PushSubscription stores a web push subscription for a user.
type PushSubscription struct {
	ID        uuid.UUID `json:"id"`
	UserID    uuid.UUID `json:"user_id"`
	Endpoint  string    `json:"endpoint"`
	P256dh    string    `json:"p256dh"`
	Auth      string    `json:"auth"`
	CreatedAt time.Time `json:"created_at"`
	// Language is the owner's app language (users.language), for the words
	// of a push; "" when they have not reported one.
	Language string `json:"-"`
}

// IntegrationCredential is a non-interactive, revocable credential issued to
// an external integration (for example Home Assistant) or, with Kind
// "widget", to the app's own home screen widgets on one device. The raw
// secret is never persisted or returned after creation.
type IntegrationCredential struct {
	ID            uuid.UUID   `json:"id"`
	UserID        uuid.UUID   `json:"user_id"`
	Name          string      `json:"name"`
	Kind          string      `json:"kind"`
	TokenPrefix   string      `json:"token_prefix"`
	GroupIDs      []uuid.UUID `json:"group_ids"`
	Scopes        []string    `json:"scopes"`
	CreatedAt     time.Time   `json:"created_at"`
	LastUsedAt    *time.Time  `json:"last_used_at,omitempty"`
	RevokedAt     *time.Time  `json:"revoked_at,omitempty"`
	ExpiresAt     *time.Time  `json:"expires_at,omitempty"`
	DeviceID      string      `json:"-"`
	LastUsedIP    string      `json:"-"`
	LastUserAgent string      `json:"-"`
}
