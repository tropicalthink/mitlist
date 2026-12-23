package services

import (
	"context"
	"errors"
	"strings"
	"sync/atomic"
	"time"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
)

// Sign-up modes, set by SIGNUP_MODE.
const (
	// SignupOpen lets anyone who reaches the server create an account.
	SignupOpen = "open"
	// SignupInvite lets the first account in, then only people who bring a
	// household invite code that still works.
	SignupInvite = "invite"
	// SignupClosed lets the first account in, then nobody new.
	SignupClosed = "closed"
)

var (
	// ErrSignupClosed answers a new account on a server that takes no more.
	ErrSignupClosed = &api.PermissionDeniedError{Message: "new accounts are closed on this server"}
	// ErrSignupNeedsInvite answers a new account without a working invite
	// code on an invite-only server.
	ErrSignupNeedsInvite = &api.PermissionDeniedError{Message: "new accounts on this server need an invite code"}
)

type signupAccounts interface {
	HasActiveAccount(ctx context.Context) (bool, error)
}

type signupInvites interface {
	GetInviteByCode(ctx context.Context, code string) (*models.GroupInvite, error)
}

// SignupPolicy decides whether a new account may be created: by password
// sign-up, by a first Google or Apple sign-in, or as a guest. Existing
// accounts are never affected: sign-in, a guest's upgrade and account
// recovery go on as before. In every mode but open the first account is
// always let in, so a fresh self-host can be set up.
type SignupPolicy struct {
	mode     string
	accounts signupAccounts
	invites  signupInvites
	// guesses holds back guessing of spoken invite codes; nil holds nothing.
	guesses *InviteGuessGuard
	// begun is set once the server is known to have an account.
	begun atomic.Bool
}

// SetInviteGuessGuard holds back guessing of spoken invite codes brought to
// a sign-up.
func (p *SignupPolicy) SetInviteGuessGuard(g *InviteGuessGuard) { p.guesses = g }

// NewSignupPolicy returns the policy for mode (empty means open).
func NewSignupPolicy(mode string, accounts signupAccounts, invites signupInvites) *SignupPolicy {
	return &SignupPolicy{mode: mode, accounts: accounts, invites: invites}
}

// Mode is the policy's mode; a nil policy is open.
func (p *SignupPolicy) Mode() string {
	if p == nil || p.mode == "" {
		return SignupOpen
	}
	return p.mode
}

// ModeNow is what a person opening the app may do now: Mode, except that a
// server without a single account says open, since its first account is let
// in whatever the mode. Told "invite" there, the app hid the sign-up form
// from the very person who had just installed the server.
func (p *SignupPolicy) ModeNow(ctx context.Context) string {
	mode := p.Mode()
	if mode == SignupOpen || p.accounts == nil || p.begun.Load() {
		return mode
	}
	exists, err := p.accounts.HasActiveAccount(ctx)
	if err != nil {
		return mode
	}
	if !exists {
		return SignupOpen
	}
	p.begun.Store(true)
	return mode
}

// Allow returns nil when a new account may be created now, given the invite
// code the person brought (empty when none).
func (p *SignupPolicy) Allow(ctx context.Context, inviteCode string) error {
	mode := p.Mode()
	if mode == SignupOpen {
		return nil
	}
	exists, err := p.accounts.HasActiveAccount(ctx)
	if err != nil {
		return err
	}
	if !exists {
		return nil
	}
	if mode != SignupInvite {
		return ErrSignupClosed
	}
	return p.checkInvite(ctx, inviteCode)
}

// AllowInvited is Allow for a new account that needs an invite whatever the
// mode: a guest on a server that does not let guests start on their own
// (GUEST_START_ENABLED off). The mode still applies: a closed server takes no
// one, invite or not.
func (p *SignupPolicy) AllowInvited(ctx context.Context, inviteCode string) error {
	if p == nil || p.invites == nil {
		return ErrSignupNeedsInvite
	}
	if err := p.Allow(ctx, inviteCode); err != nil {
		return err
	}
	return p.checkInvite(ctx, inviteCode)
}

// checkInvite accepts a code, long or spoken, that still works.
func (p *SignupPolicy) checkInvite(ctx context.Context, inviteCode string) error {
	if strings.TrimSpace(inviteCode) == "" {
		return ErrSignupNeedsInvite
	}
	invite, err := lookupInvite(ctx, p.invites, p.guesses, inviteCode)
	if err != nil {
		if errors.Is(err, errNoSuchInvite) {
			return ErrSignupNeedsInvite
		}
		return err
	}
	if !invite.ExpiresAt.After(time.Now()) {
		return ErrSignupNeedsInvite
	}
	return nil
}

type signupInviteKey struct{}

// WithSignupInvite carries the invite code a person brought to a sign-in
// that may create their account (a Google or Apple round-trip).
func WithSignupInvite(ctx context.Context, code string) context.Context {
	if code == "" {
		return ctx
	}
	return context.WithValue(ctx, signupInviteKey{}, code)
}

func signupInviteFrom(ctx context.Context) string {
	code, _ := ctx.Value(signupInviteKey{}).(string)
	return code
}
