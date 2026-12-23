package services

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
)

type fakeSignupAccounts struct{ exists bool }

func (f fakeSignupAccounts) HasActiveAccount(context.Context) (bool, error) { return f.exists, nil }

type fakeSignupInvites map[string]time.Time

func (f fakeSignupInvites) GetInviteByCode(_ context.Context, code string) (*models.GroupInvite, error) {
	exp, ok := f[code]
	if !ok {
		return nil, pgx.ErrNoRows
	}
	return &models.GroupInvite{Code: code, ExpiresAt: exp}, nil
}

func TestSignupPolicy(t *testing.T) {
	ctx := context.Background()
	invites := fakeSignupInvites{"LIVE1234": time.Now().Add(time.Hour), "OLD12345": time.Now().Add(-time.Hour)}
	cases := []struct {
		name   string
		mode   string
		exists bool
		code   string
		want   error
	}{
		{"open lets anyone in", "", true, "", nil},
		{"closed lets the first account in", SignupClosed, false, "", nil},
		{"closed keeps the next one out", SignupClosed, true, "LIVE1234", ErrSignupClosed},
		{"invite lets the first account in", SignupInvite, false, "", nil},
		{"invite without a code", SignupInvite, true, "", ErrSignupNeedsInvite},
		{"invite with a working code, any case", SignupInvite, true, " live1234 ", nil},
		{"invite with an expired code", SignupInvite, true, "OLD12345", ErrSignupNeedsInvite},
		{"invite with an unknown code", SignupInvite, true, "NOPE0000", ErrSignupNeedsInvite},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			p := NewSignupPolicy(c.mode, fakeSignupAccounts{c.exists}, invites)
			if got := p.Allow(ctx, c.code); !errors.Is(got, c.want) && got != c.want {
				t.Fatalf("Allow = %v, want %v", got, c.want)
			}
		})
	}
	// The app shows the sign-up form by this: the person who has just
	// installed an invite-only server must see it.
	for _, mode := range []string{SignupInvite, SignupClosed} {
		if got := NewSignupPolicy(mode, fakeSignupAccounts{false}, nil).ModeNow(ctx); got != SignupOpen {
			t.Fatalf("before the first account %s says %s", mode, got)
		}
		if got := NewSignupPolicy(mode, fakeSignupAccounts{true}, nil).ModeNow(ctx); got != mode {
			t.Fatalf("after the first account %s says %s", mode, got)
		}
	}
	var nilPolicy *SignupPolicy
	if nilPolicy.Mode() != SignupOpen || nilPolicy.Allow(ctx, "") != nil {
		t.Fatal("a server without a policy is open")
	}
}
