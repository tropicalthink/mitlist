package services

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ErrInviteGuessLimit answers a spoken invite code from a sender who has
// already tried too many that did not exist (or while the whole server has).
var ErrInviteGuessLimit = api.ErrTooManyRequests

// inviteGuessLimits is the database-backed fixed-window counter the guard
// keeps its budgets in (AuthRepository), so every API replica shares them.
type inviteGuessLimits interface {
	ReserveLoginAttempt(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error)
	AttemptsSpent(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error)
}

// InviteGuessGuard holds back guessing of spoken invite codes. A spoken code
// is 4 characters (about 923,000 codes), so a stranger trying codes one
// after another would soon open someone's household. The guard counts the
// spoken codes a sender presented that matched no invite (misses: a person
// who reads their code right never spends any) per IP address and across the
// whole server, each over an hour; once a budget is spent, every spoken code
// from that sender (or from anyone, for the server's budget) is refused
// before it is looked up, so a hit cannot be told from a miss. Long codes and
// links are never limited by it.
type InviteGuessGuard struct {
	counts    string
	limits    inviteGuessLimits
	perIPHour int
	perHour   int
}

// NewInviteGuessGuard returns a guard with these budgets of misses an hour
// (INVITE_CODE_GUESSES_PER_IP_HOUR, INVITE_CODE_GUESSES_PER_HOUR); zero
// leaves that budget out.
func NewInviteGuessGuard(limits inviteGuessLimits, perIPHour, perHour int) *InviteGuessGuard {
	return &InviteGuessGuard{counts: "invite-guess", limits: limits, perIPHour: perIPHour, perHour: perHour}
}

// Of is the guard with counts of its own, for another kind of code.
func (g *InviteGuessGuard) Of(counts string) *InviteGuessGuard {
	other := *g
	other.counts = counts
	return &other
}

const inviteGuessWindow = time.Hour

type inviteGuessBudget struct {
	key   string
	limit int
}

func (g *InviteGuessGuard) budgets(ctx context.Context) []inviteGuessBudget {
	var out []inviteGuessBudget
	if ip := clientIPFrom(ctx); ip != "" && g.perIPHour > 0 {
		digest := sha256.Sum256([]byte(ip))
		out = append(out, inviteGuessBudget{g.counts + ":ip:" + hex.EncodeToString(digest[:]), g.perIPHour})
	}
	if g.perHour > 0 {
		out = append(out, inviteGuessBudget{g.counts + ":all", g.perHour})
	}
	return out
}

// Check refuses a spoken code from a sender whose budget is spent. A nil
// guard allows everything.
func (g *InviteGuessGuard) Check(ctx context.Context) error {
	if g == nil || g.limits == nil {
		return nil
	}
	var checks []func(context.Context) error
	for _, b := range g.budgets(ctx) {
		checks = append(checks, func(ctx context.Context) error {
			spent, err := g.limits.AttemptsSpent(ctx, b.key, b.limit, inviteGuessWindow)
			if err == nil && spent {
				err = ErrInviteGuessLimit
			}
			return err
		})
	}
	return trip.Together(ctx, checks...)
}

// Guard runs open, which looks up what code opens, for whoever may still guess
// spoken codes: one that opens nothing (pgx.ErrNoRows) counts against its
// sender. It returns errNoSuchInvite for a code that opens nothing. open runs
// beside the check, and must ask allowed before it changes anything.
func (g *InviteGuessGuard) Guard(ctx context.Context, code string, open func(ctx context.Context, allowed func() error) error) error {
	spoken := IsSpokenInviteCode(code)
	checked := make(chan struct{})
	refused := errors.New("the invite guess check did not end")
	err := trip.Together(ctx, func(ctx context.Context) error {
		defer close(checked)
		var err error
		if spoken {
			err = g.Check(ctx)
		}
		refused = err
		return err
	}, func(ctx context.Context) error {
		return open(ctx, func() error {
			trip.Pause(ctx, func() { <-checked })
			return refused
		})
	})
	if !errors.Is(err, pgx.ErrNoRows) && !isNotFound(err) {
		return err
	}
	if spoken {
		if err := g.Miss(ctx); err != nil {
			return err
		}
	}
	return errNoSuchInvite
}

// Miss records a spoken code that matched no invite.
func (g *InviteGuessGuard) Miss(ctx context.Context) error {
	if g == nil || g.limits == nil {
		return nil
	}
	for _, b := range g.budgets(ctx) {
		if _, err := g.limits.ReserveLoginAttempt(ctx, b.key, b.limit, inviteGuessWindow); err != nil {
			return err
		}
	}
	return nil
}

type clientIPKey struct{}

// WithClientIP carries the caller's address (middleware.ExtractIP) to the
// services that budget by it.
func WithClientIP(ctx context.Context, ip string) context.Context {
	if ip == "" {
		return ctx
	}
	return context.WithValue(ctx, clientIPKey{}, ip)
}

func clientIPFrom(ctx context.Context) string {
	ip, _ := ctx.Value(clientIPKey{}).(string)
	return ip
}
