package middleware

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

const maxIdempotencyBodyBytes = 2 << 20

type idempotencyDB interface {
	Exec(ctx context.Context, sql string, arguments ...any) (pgconn.CommandTag, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	// WriteRowOr is QueryRow for a write that travels beside the session's
	// check, or as ahead with a change saved beside it (trip.DB).
	WriteRowOr(ctx context.Context, ahead, sql string, args ...any) pgx.Row
}

type idempotencyRecord struct {
	requestHash string
	state       string
	status      int
	contentType string
	body        []byte
}

// Idempotency makes authenticated mutations replay-safe. Clients send a stable
// Idempotency-Key for an outbox operation; the first response is persisted and
// later attempts receive that exact result without executing the handler again.
//
// What it keeps for itself is written with synchronous_commit off, and the
// record after the answer: the claim is in the log before the change it
// guards, so whatever keeps the change keeps the claim, and a record that is
// lost leaves the key as a node that died does (see staleClaim).
func Idempotency(db idempotencyDB) func(http.Handler) http.Handler {
	later := &records{db: db, open: map[recordKey]chan struct{}{}}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			key := strings.TrimSpace(r.Header.Get("Idempotency-Key"))
			if key == "" || !isMutation(r.Method) {
				if asksItself(r) {
					r = r.WithContext(context.WithValue(r.Context(), recordsKey{}, later))
				}
				next.ServeHTTP(w, r)
				return
			}
			if len(key) > 128 {
				http.Error(w, "invalid idempotency key", http.StatusBadRequest)
				return
			}
			userID, err := uuid.Parse(UserIDFromContext(r.Context()))
			if err != nil {
				http.Error(w, "authentication required", http.StatusUnauthorized)
				return
			}
			body, err := io.ReadAll(io.LimitReader(r.Body, maxIdempotencyBodyBytes+1))
			if err != nil || len(body) > maxIdempotencyBodyBytes {
				http.Error(w, "request body too large for idempotent replay", http.StatusRequestEntityTooLarge)
				return
			}
			r.Body = io.NopCloser(bytes.NewReader(body))
			requestHash := requestHash(r.Method, r.URL.RequestURI(), body)

			later.wait(r.Context(), recordKey{userID, key})
			// The key is asked for beside the session's check and the
			// handler's first reads. Until both are granted the handler writes
			// nothing (trip.WritesAfter), and what it answers stays here.
			taken := takeKey(r.Context(), db, userID, key, requestHash)
			asked := sessionOf(r.Context())
			run := func(ctx context.Context, again func(context.Context) bool) *bufferedResponse {
				r := r.WithContext(replay.WithRequest(ctx, userID, key, requestHash, again))
				r.Body = io.NopCloser(bytes.NewReader(body))
				recorder := newBufferedResponse()
				// The handler writes into the buffer; keep the request's error
				// reporting scope on it so a 5xx still names its request.
				next.ServeHTTP(api.ReportErrorsTo(recorder, api.ReportingHub(w)), r)
				return recorder
			}
			// However the handler ends, a panic included, the key must not stay
			// claimed: every retry would be told to wait for it.
			answered := false
			defer func() {
				if claimed, _, err := taken.answer(r.Context()); (claimed || err != nil) && !answered {
					// With an error the claim may have been saved all the
					// same, its answer lost with the connection.
					releaseIdempotency(r.Context(), db, userID, key, taken.token)
				}
			}()

			var recorder *bufferedResponse
			redo := true
			ahead := trip.Travels(r.Context())
			if !ahead {
				ahead, _, _ = taken.answer(r.Context())
			}
			if ahead {
				redo = false
				recorder = run(trip.WritesAfter(r.Context(), func(ctx context.Context) error {
					if claimed, _, err := taken.answer(ctx); err != nil || !claimed {
						return errKeyTaken
					}
					return nil
				}, func() []trip.Statement { return taken.proof(userID, key) }), func(ctx context.Context) bool {
					_, again, _ := taken.answer(ctx)
					return again && trip.Permitted(ctx) == nil
				})
			}
			if asked != nil && asked.stands(r.Context()) != nil {
				return // the answer is the refusal (heldAnswer), and the key is free again
			}
			if asked != nil {
				redo = redo || !asked.kept()
				asked.settle(r.Context())
			}
			claimed, again, err := taken.answer(r.Context())
			if err == nil && !claimed {
				claimed, again, err = replayIdempotency(w, r, db, userID, key, requestHash, taken.token)
				if err == nil && !claimed {
					return
				}
				taken = &keyAsked{claimed: claimed, err: err, token: taken.token, wait: func(context.Context) {}}
				redo = true
			}
			if err != nil {
				api.WriteError(w, fmt.Errorf("reserve idempotent request: %w", err))
				return
			}
			if redo {
				// It ran on what turned out otherwise, and so wrote nothing:
				// again, now that everything is known.
				recorder = run(r.Context(), func(context.Context) bool { return again })
			}
			status := recorder.status
			if status == 0 {
				status = http.StatusOK
			}
			// The handler has run; the record must be finalised even when the
			// client has already gone away (mobile timeout, tunnel hiccup). With
			// the request context a cancelled client left the key 'processing'
			// until it went stale, and every retry of the same op got 409 until then.
			//
			// Only what was done is remembered. A refusal is worked out afresh
			// each time: it may have been about the moment (over a limit,
			// signed out, a household not joined yet), and "Try again" on the
			// phone sends the same key.
			answered = true
			later.add(r.Context(), record{
				recordKey: recordKey{userID, key}, token: taken.token, status: status,
				contentType: recorder.header.Get("Content-Type"), body: recorder.body.Bytes(),
			})
			recorder.copyTo(w, status)
		})
	}
}

// errKeyTaken refuses a handler's writes when its key turned out to be another
// try's. Nobody hears it: the answer is that try's.
var errKeyTaken = fmt.Errorf("the idempotency key is taken: %w", api.ErrPermissionDenied)

// keyAsked is a claim that may still be under way.
type keyAsked struct {
	// token tells this request's claim from another try's.
	token          string
	claimed, again bool
	err            error
	wait           func(context.Context)
}

func takeKey(ctx context.Context, db idempotencyDB, userID uuid.UUID, key, requestHash string) *keyAsked {
	k := &keyAsked{err: errBrokeOff, token: uuid.NewString()}
	k.wait = trip.Beside(ctx, func(ctx context.Context) {
		k.claimed, k.again, k.err = claimIdempotency(ctx, db, userID, key, requestHash, k.token)
	})
	return k
}

// proof stands in for answer in the transaction of a change that does not
// wait for it: the key was taken in this very transaction, by a first try.
func (k *keyAsked) proof(userID uuid.UUID, key string) []trip.Statement {
	return []trip.Statement{trip.Check(errKeyTaken, `EXISTS (SELECT 1 FROM request_idempotency
		WHERE user_id = $1 AND idempotency_key = $2 AND response_content_type = $3 AND created_at = NOW())`, userID, key, k.token)}
}

func (k *keyAsked) answer(ctx context.Context) (claimed, again bool, err error) {
	k.wait(ctx)
	return k.claimed, k.again, k.err
}

// Hasty lets a change's handler start its reads before its session and its
// key are granted. Its writes to the database wait for both by themselves;
// it may do nothing else that is seen outside this process before its first
// write (tell the live stream, send a mail, call another server), as it may
// still be refused or turn out to be a repeat. Every other handler of a
// change waits when it asks who is asking.
func Hasty(h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		h(w, r.WithContext(context.WithValue(r.Context(), hastyKey{}, true)))
	}
}

type hastyKey struct{}

// Settled is false for a change that is refused or a repeat; it waits until
// that is known, unless the handler is Hasty or only reads.
func Settled(r *http.Request) bool {
	return !isMutation(r.Method) || r.Context().Value(hastyKey{}) != nil || trip.Permitted(r.Context()) == nil
}

// staleClaim is how long a key whose request never ended (its node died)
// keeps retries waiting. A request ends well within it (Deadline).
const staleClaim = "1 minute"

// afterAnswer runs a write that has to happen although the request is over,
// trying again when the database connection was just lost.
func afterAnswer(ctx context.Context, write func(context.Context) error) error {
	ctx = trip.Alone(ctx)
	var err error
	for try := range 3 {
		if try > 0 {
			time.Sleep(200 * time.Millisecond)
		}
		attempt, cancel := context.WithTimeout(ctx, 3*time.Second)
		err = write(attempt)
		cancel()
		if err == nil || !api.Unavailable(err) {
			break
		}
	}
	if err != nil {
		logger.FromContext(ctx).Error().Err(err).Msg("idempotency record not updated")
	}
	return err
}

// releaseIdempotency lets the key be claimed again at once. The row stays,
// so the next claim knows that a try may have run (replay.ID). Only the claim
// made with token is let go, never one another try has taken since.
func releaseIdempotency(ctx context.Context, db idempotencyDB, userID uuid.UUID, key, token string) {
	release := func(ctx context.Context) error {
		_, err := db.Exec(ctx, `
			UPDATE request_idempotency SET created_at = 'epoch'
			WHERE user_id = $1 AND idempotency_key = $2 AND state = 'processing' AND response_content_type = $3
		`, userID, key, token)
		return err
	}
	if err := afterAnswer(ctx, release); err == nil || !api.Unavailable(err) {
		return
	}
	// The database is away. Once it is back, the phone's next try should not
	// have to wait until the claim goes stale.
	safego.Go("release idempotency key", func() {
		for until := time.Now().Add(45 * time.Second); time.Now().Before(until); {
			time.Sleep(2 * time.Second)
			if afterAnswer(ctx, release) == nil {
				return
			}
		}
	})
}

// claimFirst is claimIdempotency's statement within the transaction of the
// change it guards: only for a key nobody has sent before, and as lasting as
// the change.
const claimFirst = `
	INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, response_content_type)
	SELECT $1::uuid, $2, $3, $5 WHERE $4::interval IS NOT NULL
	ON CONFLICT DO NOTHING RETURNING false`

// claimIdempotency takes the key for this request; again says a try before
// it may have run. Until the request is done its row carries token where the
// answer's content type goes.
func claimIdempotency(ctx context.Context, db idempotencyDB, userID uuid.UUID, key, requestHash, token string) (claimed, again bool, err error) {
	// An expired row is claimed afresh here; the daily dead-row-prune job
	// deletes the rest.
	err = db.WriteRowOr(ctx, claimFirst, `
		INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, response_content_type)
		SELECT $1::uuid, $2, $3, $5 FROM set_config('synchronous_commit', 'off', true)
		ON CONFLICT (user_id, idempotency_key) DO UPDATE SET
			request_hash = EXCLUDED.request_hash, state = 'processing', created_at = NOW(),
			response_status = NULL, response_content_type = EXCLUDED.response_content_type, response_body = NULL,
			completed_at = NULL, expires_at = NOW() + INTERVAL '7 days'
		WHERE request_idempotency.expires_at < NOW()
		   OR (request_idempotency.state = 'processing'
		       AND request_idempotency.created_at < NOW() - $4::interval)
		RETURNING xmax <> 0
	`, userID, key, requestHash, staleClaim, token).Scan(&again)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, false, nil
	}
	return err == nil, again, err
}

// replayPatience is how long a repeated request waits for the first one's
// record: it is written just after the answer, and through the other server
// a phone can be quicker than that.
var replayPatience = []time.Duration{0, 30 * time.Millisecond, 70 * time.Millisecond, 150 * time.Millisecond, 250 * time.Millisecond, 500 * time.Millisecond}

// replayIdempotency answers a request whose key is taken with what its first
// try was answered. When that try left nothing to repeat it claims the key
// for this one instead.
func replayIdempotency(w http.ResponseWriter, r *http.Request, db idempotencyDB, userID uuid.UUID, key, requestHash, token string) (claimed, again bool, err error) {
	var record idempotencyRecord
	for _, wait := range replayPatience {
		if wait > 0 {
			select {
			case <-time.After(wait):
			case <-r.Context().Done():
				return false, false, r.Context().Err()
			}
		}
		var released bool
		err := db.QueryRow(r.Context(), `
			SELECT request_hash, state, COALESCE(response_status, 0),
			       COALESCE(response_content_type, ''), COALESCE(response_body, ''::bytea), created_at = 'epoch'
			FROM request_idempotency WHERE user_id = $1 AND idempotency_key = $2
		`, userID, key).Scan(&record.requestHash, &record.state, &record.status, &record.contentType, &record.body, &released)
		if err != nil {
			return false, false, err
		}
		if released {
			if claimed, again, err = claimIdempotency(r.Context(), db, userID, key, requestHash, token); claimed || err != nil {
				return claimed, again, err
			}
			continue
		}
		if record.requestHash != requestHash || record.state == "completed" {
			break
		}
	}
	if record.requestHash != requestHash {
		http.Error(w, "idempotency key was already used for a different request", http.StatusConflict)
		return false, false, nil
	}
	if record.state != "completed" {
		w.Header().Set("Retry-After", "2")
		http.Error(w, "request with this idempotency key is still processing", http.StatusConflict)
		return false, false, nil
	}
	if record.contentType != "" {
		w.Header().Set("Content-Type", record.contentType)
	}
	w.Header().Set("Idempotency-Replayed", "true")
	w.WriteHeader(record.status)
	_, _ = w.Write(record.body)
	return false, false, nil
}

func isMutation(method string) bool {
	switch method {
	case http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete:
		return true
	default:
		return false
	}
}

type bufferedResponse struct {
	header http.Header
	body   bytes.Buffer
	status int
}

func newBufferedResponse() *bufferedResponse    { return &bufferedResponse{header: make(http.Header)} }
func (r *bufferedResponse) Header() http.Header { return r.header }
func (r *bufferedResponse) WriteHeader(status int) {
	if r.status == 0 {
		r.status = status
	}
}
func (r *bufferedResponse) Write(body []byte) (int, error) {
	if r.status == 0 {
		r.status = http.StatusOK
	}
	return r.body.Write(body)
}
func (r *bufferedResponse) copyTo(w http.ResponseWriter, status int) {
	for key, values := range r.header {
		for _, value := range values {
			w.Header().Add(key, value)
		}
	}
	w.WriteHeader(status)
	_, _ = w.Write(r.body.Bytes())
}
