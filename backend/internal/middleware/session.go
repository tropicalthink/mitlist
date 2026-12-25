package middleware

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"slices"
	"strings"
	"sync"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// Together lets the queries of a request travel to the database together
// (internal/trip), the check of its session among them. Without it the check
// is done before the handler starts.
func Together(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, end := trip.Start(r.Context())
		defer end()
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

// session is one request's question whether its session still stands and
// which households its user lives in. It is asked on every request, of the
// database, never of a memory: a session revoked or a membership ended
// through the other server counts from the next request here.
type session struct {
	id   uuid.UUID
	user *models.User
	err  error
	wait func(context.Context)
	done chan struct{}
	// proof stands in for the answer in the transaction of a change that does
	// not wait for it.
	proof func() []trip.Statement

	mu sync.Mutex
	// promised are the households LivesIn said yes to before it knew.
	promised []uuid.UUID
	// guessed: Reader answered before it knew.
	guessed bool
	// known: a second run gets no more guesses (settle).
	known bool
}

// askSession sends the question off, beside the request where it can.
func askSession(ctx context.Context, id uuid.UUID, check func(context.Context) (*models.User, error)) *session {
	s := &session{id: id, done: make(chan struct{})}
	s.wait = trip.Beside(ctx, func(ctx context.Context) {
		defer close(s.done)
		s.user, s.err = check(ctx)
	})
	return s
}

// errBrokeOff is the server's fault, not the session's: no 401, which would
// sign the person out.
var errBrokeOff = errors.New("the session check broke off")

// stands waits for the answer: nil when the session is good.
func (s *session) stands(ctx context.Context) error {
	s.wait(ctx)
	if s.err == nil && s.user == nil {
		return errBrokeOff
	}
	return s.err
}

// User is api.Session's.
func (s *session) User(ctx context.Context) *models.User {
	if s.stands(ctx) != nil {
		return nil
	}
	return s.user
}

// CallerID is api.Session's.
func (s *session) CallerID() uuid.UUID { return s.id }

func (s *session) checked() bool {
	if s.known {
		return true
	}
	select {
	case <-s.done:
		return true
	default:
		return false
	}
}

// Reader is api.Session's.
func (s *session) Reader() *models.User {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.checked() {
		return s.user
	}
	s.guessed = true
	return &models.User{ID: s.id, IsActive: true, IsVerified: true}
}

// LivesIn is api.Session's.
func (s *session) LivesIn(groupID uuid.UUID) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.checked() {
		return s.user != nil && slices.Contains(s.user.Households, groupID)
	}
	s.promised = append(s.promised, groupID)
	return true
}

// kept reports, once the session is known to stand, whether what Reader and
// LivesIn said of its user is so.
func (s *session) kept() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.guessed && (!s.user.IsActive || !s.user.IsVerified) {
		return false
	}
	for _, groupID := range s.promised {
		if !slices.Contains(s.user.Households, groupID) {
			return false
		}
	}
	return true
}

// settle forgets what was said before the session was known, once it is: what
// runs from here on is told only what is so.
func (s *session) settle(ctx context.Context) {
	s.wait(ctx)
	s.mu.Lock()
	defer s.mu.Unlock()
	s.known, s.guessed, s.promised = true, false, nil
}

type sessionKey struct{}

// sessionOf is ctx's session while it is being checked beside the request,
// nil where it was checked before.
func sessionOf(ctx context.Context) *session {
	s, _ := ctx.Value(sessionKey{}).(*session)
	return s
}

// readsAhead reports whether r's handler can start before the session is
// checked: one that only reads, whose answer waits for the check.
func readsAhead(r *http.Request) bool {
	return r.Method == http.MethodGet || r.Method == http.MethodHead
}

// claimsKey reports whether Idempotency will take r's key: it asks for that
// together with the session, and goes on only when both are granted.
func claimsKey(r *http.Request) bool {
	return isMutation(r.Method) && strings.TrimSpace(r.Header.Get("Idempotency-Key")) != ""
}

// asksItself reports whether r is a batch of changes (POST /lists/ops), each
// with its own key: its handler waits for the session's check itself, except
// for a change it saves ahead of that (trip.DB.Ahead).
func asksItself(r *http.Request) bool {
	return r.Method == http.MethodPost && strings.HasSuffix(r.URL.Path, "/lists/ops")
}

// serveAhead runs next while the session is still being checked. Until that
// is done nothing is written to the database (trip.WritesAfter) and nothing
// of the answer leaves, not a header.
//
// If the session does not stand, refuse answers instead. If it does but a
// household the handler read for is not the caller's, what it said is thrown
// away and it runs again, now that every check has its answer: it then says
// what it says to someone who does not live there.
func serveAhead(next http.Handler, w http.ResponseWriter, r *http.Request, s *session, refuse func(http.ResponseWriter, error)) {
	ctx := context.WithValue(r.Context(), sessionKey{}, s)
	ctx = api.WithSession(ctx, s)
	first := trip.WritesAfter(ctx, func(ctx context.Context) error {
		if err := s.stands(ctx); err != nil {
			return err
		}
		if !s.kept() {
			return api.ErrPermissionDenied
		}
		return nil
	}, s.proof)
	again := func() {}
	if asksItself(r) {
		body, err := io.ReadAll(io.LimitReader(r.Body, maxIdempotencyBodyBytes))
		if err != nil {
			body = nil // the handler says that it cannot be read
		}
		again = func() { r.Body = io.NopCloser(bytes.NewReader(body)) }
		again()
	}
	before := w.Header().Clone()
	held := &heldAnswer{ResponseWriter: w, granted: sync.OnceValue(func() bool { return s.stands(ctx) == nil && s.kept() })}
	next.ServeHTTP(held, r.WithContext(first))
	if held.granted() {
		return
	}
	header := w.Header()
	for name := range header {
		if !slices.Equal(header[name], before[name]) {
			delete(header, name)
		}
	}
	if err := s.stands(ctx); err != nil {
		refuse(w, err)
		return
	}
	// A change with a key has run again already, where its body is at hand
	// (Idempotency), so this is a read, or asksItself.
	s.settle(ctx)
	again()
	next.ServeHTTP(w, r.WithContext(ctx))
}

// heldAnswer lets an answer through once it is granted, and drops it when it
// is not.
type heldAnswer struct {
	http.ResponseWriter
	granted func() bool
}

func (w *heldAnswer) WriteHeader(status int) {
	if w.granted() {
		w.ResponseWriter.WriteHeader(status)
	}
}

func (w *heldAnswer) Write(b []byte) (int, error) {
	if !w.granted() {
		return len(b), nil
	}
	return w.ResponseWriter.Write(b)
}

func (w *heldAnswer) Flush() {
	if w.granted() {
		_ = http.NewResponseController(w.ResponseWriter).Flush()
	}
}

// Unwrap is for the error reporting scope and deadlines of the writer below.
func (w *heldAnswer) Unwrap() http.ResponseWriter { return w.ResponseWriter }
