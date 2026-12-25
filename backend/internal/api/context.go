package api

import (
	"context"
	"slices"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
)

type ctxKey int

const (
	userCtxKey ctxKey = iota
	sessionCtxKey
)

// WithUser injects a user into the context.
func WithUser(ctx context.Context, user *models.User) context.Context {
	return context.WithValue(ctx, userCtxKey, user)
}

// Session is the check of a request's session, which may still be under way.
// Until it is done it answers what will be true of every request that is
// answered at all, and remembers what it said: nothing of the answer leaves
// before that is known to be so (middleware.serveAhead).
type Session interface {
	// CallerID is who the request says it comes from, by a token this
	// server signed.
	CallerID() uuid.UUID
	// User waits for the check; nil when the session does not stand.
	User(ctx context.Context) *models.User
	// Reader does not wait: while the check is under way it is a user with
	// only the id filled in, active and verified.
	Reader() *models.User
	// LivesIn says whether the caller lives in the household, or yes while
	// the check is under way.
	LivesIn(groupID uuid.UUID) bool
}

// WithSession is WithUser for a request whose session is still being checked.
func WithSession(ctx context.Context, session Session) context.Context {
	return context.WithValue(ctx, sessionCtxKey, session)
}

// ReaderFromContext is UserFromContext for a handler that needs no more of
// the user than who it is: it does not wait for the session's check. Their
// name, email or language may be missing; ask UserFromContext for those.
func ReaderFromContext(ctx context.Context) (*models.User, bool) {
	if user, ok := ctx.Value(userCtxKey).(*models.User); ok {
		return user, ok
	}
	if session, ok := ctx.Value(sessionCtxKey).(Session); ok {
		user := session.Reader()
		return user, user != nil
	}
	return nil, false
}

// UserFromContext retrieves the user from the context, once their session is
// known to stand.
func UserFromContext(ctx context.Context) (*models.User, bool) {
	if user, ok := ctx.Value(userCtxKey).(*models.User); ok {
		return user, ok
	}
	if session, ok := ctx.Value(sessionCtxKey).(Session); ok {
		user := session.User(ctx)
		return user, user != nil
	}
	return nil, false
}

// CallerLivesIn reports whether the request's session check, which reads the
// caller's households too, answers for userID living in groupID. False says
// only that it does not: someone else, a household joined since, a request
// without a session. Then the database is asked.
func CallerLivesIn(ctx context.Context, userID, groupID uuid.UUID) bool {
	if user, ok := ctx.Value(userCtxKey).(*models.User); ok && user != nil {
		return user.ID == userID && slices.Contains(user.Households, groupID)
	}
	session, ok := ctx.Value(sessionCtxKey).(Session)
	return ok && session.CallerID() == userID && session.LivesIn(groupID)
}
