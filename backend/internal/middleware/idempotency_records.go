package middleware

import (
	"context"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/safego"
)

type recordKey struct {
	userID uuid.UUID
	key    string
}

// record is how a request with an idempotency key ended.
type record struct {
	recordKey
	status      int
	contentType string
	body        []byte
	written     chan struct{}
}

// done reports whether the request did something, which a repeat must not do
// again. A refusal is worked out afresh each time: it may have been about the
// moment (over a limit, signed out, a household not joined yet), and "Try
// again" on the phone sends the same key.
func (r record) done() bool { return r.status < 400 }

// maxRecordsWaiting is how many answers may be waiting for their record; past
// that a request waits for its own before it answers.
const maxRecordsWaiting = 512

// records writes how requests ended, after they were answered: whatever came
// in while the last ones were written goes in one statement.
type records struct {
	db idempotencyDB

	mu      sync.Mutex
	queue   []record
	writing bool
	// open holds the keys whose record is on its way, for a repeat that
	// arrives here before it is written.
	open map[recordKey]chan struct{}
}

// add has rec written. Shutdown waits for it (safego).
func (l *records) add(ctx context.Context, rec record) {
	rec.written = make(chan struct{})
	l.mu.Lock()
	l.queue = append(l.queue, rec)
	l.open[rec.recordKey] = rec.written
	full := len(l.open) > maxRecordsWaiting
	start := !l.writing
	l.writing = true
	l.mu.Unlock()
	if start {
		ctx := context.WithoutCancel(ctx)
		safego.Go("write idempotency records", func() { l.writeAll(ctx) })
	}
	if full {
		<-rec.written
	}
}

// wait returns once no record of key is on its way.
func (l *records) wait(ctx context.Context, key recordKey) {
	l.mu.Lock()
	written := l.open[key]
	l.mu.Unlock()
	if written == nil {
		return
	}
	select {
	case <-written:
	case <-ctx.Done():
	case <-time.After(2 * time.Second):
	}
}

func (l *records) writeAll(ctx context.Context) {
	for {
		l.mu.Lock()
		batch := l.queue
		l.queue = nil
		if len(batch) == 0 {
			l.writing = false
			l.mu.Unlock()
			return
		}
		l.mu.Unlock()
		_ = safego.Run("write idempotency records", func() { l.write(ctx, batch) })
		l.mu.Lock()
		for _, rec := range batch {
			close(rec.written)
			if l.open[rec.recordKey] == rec.written {
				delete(l.open, rec.recordKey)
			}
		}
		l.mu.Unlock()
	}
}

func (l *records) write(ctx context.Context, batch []record) {
	var users, refused []uuid.UUID
	var keys, types, refusedKeys []string
	var statuses []int32
	var bodies [][]byte
	for _, rec := range batch {
		if !rec.done() {
			refused, refusedKeys = append(refused, rec.userID), append(refusedKeys, rec.key)
			continue
		}
		users, keys = append(users, rec.userID), append(keys, rec.key)
		statuses, types, bodies = append(statuses, int32(rec.status)), append(types, rec.contentType), append(bodies, rec.body)
	}
	if len(users) > 0 {
		err := afterAnswer(ctx, func(ctx context.Context) error {
			_, err := l.db.Exec(ctx, `
				UPDATE request_idempotency r
				SET state = 'completed', response_status = a.status, response_content_type = a.content_type,
				    response_body = a.body, completed_at = NOW()
				FROM unnest($1::uuid[], $2::text[], $3::int[], $4::text[], $5::bytea[]) AS a(user_id, key, status, content_type, body),
				     set_config('synchronous_commit', 'off', true)
				WHERE r.user_id = a.user_id AND r.idempotency_key = a.key
			`, users, keys, statuses, types, bodies)
			return err
		})
		if err != nil {
			for i, userID := range users {
				releaseIdempotency(ctx, l.db, userID, keys[i])
			}
		}
	}
	for i, userID := range refused {
		releaseIdempotency(ctx, l.db, userID, refusedKeys[i])
	}
}
