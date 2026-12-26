package services

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// A hand-over makes someone signed in here the same person on another device:
// a guest who joined in a browser and then installs the app, or the app's
// person at a computer. The signed-in side asks for a code; the other side
// shows whose it is and, once the person says so, opens a session with it.
//
// Whoever presents the code becomes that person, so it works once, for ten
// minutes, dies when they sign out, and misses count against the guess limits.

// handoverCodeLen is how many characters of inviteAlphabet a code has
// (31^8, about 850 billion). Between a spoken invite's four and a long
// invite's twenty and more, so the field for codes can tell them apart.
const handoverCodeLen = 8

const handoverTTL = 10 * time.Minute

var errNoSuchHandover = &api.NotFoundError{Resource: "hand-over code"}

type handoverStore interface {
	CreateOAuthHandoff(ctx context.Context, codeHash string, userID uuid.UUID, expiresAt time.Time) error
	// Handover reads whose code this is and where they live, while it can
	// still be used; pgx.ErrNoRows otherwise.
	Handover(ctx context.Context, codeHash string) (*models.User, []string, error)
	// TakeHandover spends the code and saves with in the same transaction;
	// pgx.ErrNoRows when it was spent before.
	TakeHandover(ctx context.Context, codeHash string, with trip.Statement) error
	HandoverTaken(ctx context.Context, codeHash string, userID uuid.UUID) (bool, error)
}

type handoverSessions interface {
	OpenSession(userID string, roles []string) (trip.Statement, func() (access, refresh string, err error), error)
	KeepOnly(ctx context.Context, userID uuid.UUID, refreshToken string) error
}

// HandoverService hands someone's session over to another device.
type HandoverService struct {
	store    handoverStore
	sessions handoverSessions
	guesses  *InviteGuessGuard
	key      []byte
}

// NewHandoverService creates the service. secret keys the digests codes are
// kept as; guesses holds back whoever tries codes.
func NewHandoverService(store handoverStore, sessions handoverSessions, guesses *InviteGuessGuard, secret string) *HandoverService {
	return &HandoverService{store: store, sessions: sessions, guesses: guesses, key: []byte(secret)}
}

// HandoverView is what the other device shows before anyone goes on there.
type HandoverView struct {
	UserID     string   `json:"user_id"`
	Name       string   `json:"name"`
	IsGuest    bool     `json:"is_guest"`
	Households []string `json:"households"`
}

func (s *HandoverService) digest(code string) string {
	mac := hmac.New(sha256.New, s.key)
	mac.Write([]byte("handover:" + code))
	return hex.EncodeToString(mac.Sum(nil))
}

// handoverCode is a code as typed, read or scanned, made comparable; empty
// when it cannot be one.
func handoverCode(typed string) string {
	code := strings.NewReplacer("-", "", " ", "").Replace(NormalizeInviteCode(typed))
	if len(code) != handoverCodeLen || strings.Trim(code, inviteAlphabet) != "" {
		return ""
	}
	return code
}

// Open answers a new code, written in two halves, and when it ends.
func (s *HandoverService) Open(ctx context.Context, userID uuid.UUID) (code string, until time.Time, err error) {
	code, err = randToken(handoverCodeLen)
	if err != nil {
		return "", time.Time{}, err
	}
	until = time.Now().UTC().Add(handoverTTL).Truncate(time.Second)
	if err := s.store.CreateOAuthHandoff(ctx, s.digest(code), userID, until); err != nil {
		return "", time.Time{}, err
	}
	return code[:handoverCodeLen/2] + "-" + code[handoverCodeLen/2:], until, nil
}

// Look says whose code it is, without spending it.
func (s *HandoverService) Look(ctx context.Context, typed string) (*HandoverView, error) {
	user, households, err := s.whose(ctx, handoverCode(typed))
	if err != nil {
		return nil, err
	}
	name := user.FirstName
	if !user.HasOwnName() { // the two words a guest was given
		name = strings.TrimSpace(user.FirstName + " " + user.LastName)
	}
	return &HandoverView{UserID: user.ID.String(), Name: name, IsGuest: user.IsGuest, Households: households}, nil
}

func (s *HandoverService) whose(ctx context.Context, code string) (user *models.User, households []string, err error) {
	if code == "" {
		return nil, nil, errNoSuchHandover
	}
	err = trip.Together(ctx, s.guesses.Check, func(ctx context.Context) (err error) {
		user, households, err = s.store.Handover(ctx, s.digest(code))
		return err
	})
	if errors.Is(err, pgx.ErrNoRows) {
		if err = s.guesses.Miss(ctx); err == nil {
			err = errNoSuchHandover
		}
	}
	return user, households, err
}

// Take spends the code and signs its person in.
func (s *HandoverService) Take(ctx context.Context, typed string) (user *models.User, access, refresh string, err error) {
	code := handoverCode(typed)
	user, _, err = s.whose(ctx, code)
	if err != nil {
		return nil, "", "", err
	}
	var roles []string
	if user.IsGuest {
		roles = []string{"guest"}
	}
	opening, tokens, err := s.sessions.OpenSession(user.ID.String(), roles)
	if err != nil {
		return nil, "", "", err
	}
	if err = s.store.TakeHandover(ctx, s.digest(code), opening); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			err = errNoSuchHandover
		}
		return nil, "", "", err
	}
	access, refresh, err = tokens()
	return user, access, refresh, err
}

// Taken tells the person who asked for a code whether it was used.
func (s *HandoverService) Taken(ctx context.Context, userID uuid.UUID, typed string) (bool, error) {
	taken, err := s.store.HandoverTaken(ctx, s.digest(handoverCode(typed)), userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, errNoSuchHandover
	}
	return taken, err
}

// SignOutOthers ends every session of the person but the one refreshToken is
// of, and the codes they asked for.
func (s *HandoverService) SignOutOthers(ctx context.Context, userID uuid.UUID, refreshToken string) error {
	return s.sessions.KeepOnly(ctx, userID, refreshToken)
}
