package middleware

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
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
	"github.com/mitlist-app/mitlist/pkg/logger"
)

const maxIdempotencyBodyBytes = 2 << 20

type idempotencyDB interface {
	Exec(ctx context.Context, sql string, arguments ...any) (pgconn.CommandTag, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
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
func Idempotency(db idempotencyDB) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			key := strings.TrimSpace(r.Header.Get("Idempotency-Key"))
			if key == "" || !isMutation(r.Method) {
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
			digest := sha256.Sum256(append([]byte(r.Method+"\n"+r.URL.RequestURI()+"\n"), body...))
			requestHash := hex.EncodeToString(digest[:])

			claimed, again, err := claimIdempotency(r.Context(), db, userID, key, requestHash)
			if err != nil {
				api.WriteError(w, fmt.Errorf("reserve idempotent request: %w", err))
				return
			}
			if !claimed {
				replayIdempotency(w, r, db, userID, key, requestHash)
				return
			}

			// However the handler ends, a panic included, the key must not stay
			// claimed: every retry would be told to wait for it.
			answered := false
			defer func() {
				if !answered {
					releaseIdempotency(r.Context(), db, userID, key)
				}
			}()
			r = r.WithContext(replay.WithRequest(r.Context(), userID, key, requestHash, again))
			recorder := newBufferedResponse()
			// The handler writes into the buffer; keep the request's error
			// reporting scope on it so a 5xx still names its request.
			next.ServeHTTP(api.ReportErrorsTo(recorder, api.ReportingHub(w)), r)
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
			if status < 400 {
				err = afterAnswer(r.Context(), func(ctx context.Context) error {
					_, err := db.Exec(ctx, `
						UPDATE request_idempotency
						SET state = 'completed', response_status = $3, response_content_type = $4,
						    response_body = $5, completed_at = NOW()
						WHERE user_id = $1 AND idempotency_key = $2
					`, userID, key, status, recorder.header.Get("Content-Type"), recorder.body.Bytes())
					return err
				})
				// The change is saved either way, so the phone is told so.
				answered = err == nil
			}
			recorder.copyTo(w, status)
		})
	}
}

// staleClaim is how long a key whose request never ended (its node died)
// keeps retries waiting. A request ends well within it (Deadline).
const staleClaim = "1 minute"

// afterAnswer runs a write that has to happen although the request is over,
// trying again when the database connection was just lost.
func afterAnswer(ctx context.Context, write func(context.Context) error) error {
	ctx = context.WithoutCancel(ctx)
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
// so the next claim knows that a try may have run (replay.ID).
func releaseIdempotency(ctx context.Context, db idempotencyDB, userID uuid.UUID, key string) {
	release := func(ctx context.Context) error {
		_, err := db.Exec(ctx, `
			UPDATE request_idempotency SET created_at = 'epoch'
			WHERE user_id = $1 AND idempotency_key = $2 AND state = 'processing'
		`, userID, key)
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

// claimIdempotency takes the key for this request; again says a try before
// it may have run.
func claimIdempotency(ctx context.Context, db idempotencyDB, userID uuid.UUID, key, requestHash string) (claimed, again bool, err error) {
	// An expired row is claimed afresh here; the daily dead-row-prune job
	// deletes the rest.
	err = db.QueryRow(ctx, `
		INSERT INTO request_idempotency (user_id, idempotency_key, request_hash)
		VALUES ($1, $2, $3)
		ON CONFLICT (user_id, idempotency_key) DO UPDATE SET
			request_hash = EXCLUDED.request_hash, state = 'processing', created_at = NOW(),
			response_status = NULL, response_content_type = NULL, response_body = NULL,
			completed_at = NULL, expires_at = NOW() + INTERVAL '7 days'
		WHERE request_idempotency.expires_at < NOW()
		   OR (request_idempotency.state = 'processing'
		       AND request_idempotency.created_at < NOW() - $4::interval)
		RETURNING xmax <> 0
	`, userID, key, requestHash, staleClaim).Scan(&again)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, false, nil
	}
	return err == nil, again, err
}

func replayIdempotency(w http.ResponseWriter, r *http.Request, db idempotencyDB, userID uuid.UUID, key, requestHash string) {
	var record idempotencyRecord
	err := db.QueryRow(r.Context(), `
		SELECT request_hash, state, COALESCE(response_status, 0),
		       COALESCE(response_content_type, ''), COALESCE(response_body, ''::bytea)
		FROM request_idempotency WHERE user_id = $1 AND idempotency_key = $2
	`, userID, key).Scan(&record.requestHash, &record.state, &record.status, &record.contentType, &record.body)
	if err != nil {
		api.WriteError(w, fmt.Errorf("replay idempotent request: %w", err))
		return
	}
	if record.requestHash != requestHash {
		http.Error(w, "idempotency key was already used for a different request", http.StatusConflict)
		return
	}
	if record.state != "completed" {
		w.Header().Set("Retry-After", "2")
		http.Error(w, "request with this idempotency key is still processing", http.StatusConflict)
		return
	}
	if record.contentType != "" {
		w.Header().Set("Content-Type", record.contentType)
	}
	w.Header().Set("Idempotency-Replayed", "true")
	w.WriteHeader(record.status)
	_, _ = w.Write(record.body)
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
