package sse

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

const postgresNotifyChannel = "mitlist_sse_events"

// ErrCursorExpired tells the transport that a reconnect cursor predates the
// retained event log. Clients must perform a normal snapshot reconciliation
// and reconnect without Last-Event-ID.
var ErrCursorExpired = errors.New("sse cursor expired")

// PostgresStore persists the SSE log and uses PostgreSQL NOTIFY as a wake-up
// signal between API instances. NOTIFY is intentionally only a hint: Watch
// reads the complete row by ID, and reconnect replay remains the correctness
// mechanism if a notification is dropped while a process is restarting.
type PostgresStore struct {
	db      *pgxpool.Pool
	origin  string
	appends atomic.Uint64

	// own holds the ids of events this store wrote whose notification has not
	// come back yet: the hub delivered them when they were published, so Watch
	// does not read them back.
	ownMu sync.Mutex
	own   map[int64]struct{}
}

// noteOwn remembers an id this store wrote (bounded: an id whose
// notification never arrives is dropped eventually, and costs one read).
func (s *PostgresStore) noteOwn(id int64) {
	s.ownMu.Lock()
	defer s.ownMu.Unlock()
	if s.own == nil {
		s.own = make(map[int64]struct{})
	}
	if len(s.own) >= 8192 {
		for old := range s.own {
			delete(s.own, old)
			break
		}
	}
	s.own[id] = struct{}{}
}

// takeOwn reports whether the notified event id is one this store wrote.
func (s *PostgresStore) takeOwn(payload string) bool {
	id, err := strconv.ParseInt(payload, 10, 64)
	if err != nil {
		return false
	}
	s.ownMu.Lock()
	defer s.ownMu.Unlock()
	_, ok := s.own[id]
	delete(s.own, id)
	return ok
}

// NewPostgresStore creates a durable event store. origin identifies this API
// process in diagnostics and is included in every event written by it.
func NewPostgresStore(db *pgxpool.Pool, origins ...string) *PostgresStore {
	var origin string
	if len(origins) > 0 {
		origin = origins[0]
	}
	if origin == "" {
		origin = uuid.NewString()
	}
	return &PostgresStore{db: db, origin: origin}
}

func (s *PostgresStore) Append(ctx context.Context, event Event) (Event, error) {
	if s == nil || s.db == nil {
		return event, fmt.Errorf("sse postgres store is not configured")
	}
	if event.GroupID == "" {
		return event, fmt.Errorf("sse event group_id is required")
	}
	if len(event.Payload) == 0 {
		event.Payload = []byte("null")
	}
	var id int64
	var version int
	var origin string
	var createdAt time.Time
	err := s.db.QueryRow(ctx, `
		INSERT INTO sse_events (group_id, event_type, payload, origin)
		VALUES ($1, $2, $3::jsonb, $4)
		RETURNING id, version, origin, created_at`,
		event.GroupID, event.Type, []byte(event.Payload), s.origin,
	).Scan(&id, &version, &origin, &createdAt)
	if err != nil {
		return event, err
	}
	s.noteOwn(id)
	event.ID = strconv.FormatInt(id, 10)
	event.Version = version
	event.Origin = origin
	event.Time = createdAt
	event.Transient = false
	s.noteAppends(ctx, 1)
	// The migration trigger emits pg_notify after this INSERT commits. Do not
	// issue a second notification here: doing so would duplicate fan-out on
	// every API instance.
	return event, nil
}

// AppendMany stores events in one INSERT, so a batch of writes commits its
// events once instead of once each. The ids follow the order of events.
func (s *PostgresStore) AppendMany(ctx context.Context, events []Event) ([]Event, error) {
	if s == nil || s.db == nil {
		return nil, fmt.Errorf("sse postgres store is not configured")
	}
	groups := make([]string, len(events))
	types := make([]string, len(events))
	payloads := make([]string, len(events))
	for i, event := range events {
		if event.GroupID == "" {
			return nil, fmt.Errorf("sse event group_id is required")
		}
		groups[i], types[i], payloads[i] = event.GroupID, event.Type, string(event.Payload)
		if len(event.Payload) == 0 {
			payloads[i] = "null"
		}
	}
	// Rows are inserted in the order of events (ORDER BY n), so their serial
	// ids rise in that order.
	rows, err := s.db.Query(ctx, `
		INSERT INTO sse_events (group_id, event_type, payload, origin)
		SELECT e.group_id::uuid, e.event_type, e.payload::jsonb, $4
		FROM unnest($1::text[], $2::text[], $3::text[]) WITH ORDINALITY AS e(group_id, event_type, payload, n)
		ORDER BY e.n
		RETURNING id, version, origin, created_at`,
		groups, types, payloads, s.origin)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	type storedRow struct {
		id        int64
		version   int
		origin    string
		createdAt time.Time
	}
	stored := make([]storedRow, 0, len(events))
	for rows.Next() {
		var row storedRow
		if err := rows.Scan(&row.id, &row.version, &row.origin, &row.createdAt); err != nil {
			return nil, err
		}
		stored = append(stored, row)
		s.noteOwn(row.id)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if len(stored) != len(events) {
		return nil, fmt.Errorf("sse: stored %d of %d events", len(stored), len(events))
	}
	sort.Slice(stored, func(i, j int) bool { return stored[i].id < stored[j].id })
	out := make([]Event, len(events))
	for i, event := range events {
		event.ID = strconv.FormatInt(stored[i].id, 10)
		event.Version = stored[i].version
		event.Origin = stored[i].origin
		event.Time = stored[i].createdAt
		event.Transient = false
		out[i] = event
	}
	s.noteAppends(ctx, uint64(len(events)))
	return out, nil
}

// noteAppends counts n stored events and, on every 256th, prunes the log.
func (s *PostgresStore) noteAppends(ctx context.Context, n uint64) {
	total := s.appends.Add(n)
	if total/256 == (total-n)/256 {
		return
	}
	// Keep the append-only log bounded. A cursor older than this retention
	// window is detected by ListAfter and reported as ErrCursorExpired.
	var deletedThrough *int64
	if err := s.db.QueryRow(ctx, `
			WITH deleted AS (
				DELETE FROM sse_events
				WHERE created_at < NOW() - INTERVAL '30 days'
				RETURNING id
			)
			SELECT MAX(id) FROM deleted`).Scan(&deletedThrough); err == nil && deletedThrough != nil {
		_, _ = s.db.Exec(ctx, `
				UPDATE sse_event_retention
				SET floor_id = GREATEST(floor_id, $1)
				WHERE singleton`, *deletedThrough)
	}
}

// Head returns the newest event id, "0" for an empty log.
func (s *PostgresStore) Head(ctx context.Context) (string, error) {
	if s == nil || s.db == nil {
		return "", fmt.Errorf("sse postgres store is not configured")
	}
	var id int64
	if err := s.db.QueryRow(ctx, `SELECT COALESCE(MAX(id), 0) FROM sse_events`).Scan(&id); err != nil {
		return "", err
	}
	return strconv.FormatInt(id, 10), nil
}

func (s *PostgresStore) ListAfter(ctx context.Context, groupID, afterID string, limit int) ([]Event, error) {
	if s == nil || s.db == nil {
		return nil, fmt.Errorf("sse postgres store is not configured")
	}
	if limit <= 0 {
		limit = 1000
	}
	after, err := strconv.ParseInt(afterID, 10, 64)
	if err != nil || after < 0 {
		return nil, fmt.Errorf("invalid sse cursor %q", afterID)
	}
	if after > 0 {
		var floor int64
		if err := s.db.QueryRow(ctx, `SELECT floor_id FROM sse_event_retention WHERE singleton`).Scan(&floor); err != nil {
			return nil, err
		}
		if after < floor {
			return nil, ErrCursorExpired
		}
		var oldest *int64
		if err := s.db.QueryRow(ctx, `SELECT MIN(id) FROM sse_events`).Scan(&oldest); err != nil {
			return nil, err
		}
		if oldest != nil && after < *oldest-1 {
			return nil, ErrCursorExpired
		}
	}
	rows, err := s.db.Query(ctx, `
		SELECT id, version, origin, created_at, event_type, group_id::text, payload
		FROM sse_events
		WHERE group_id = $1 AND id > $2
		ORDER BY id ASC
		LIMIT $3`, groupID, after, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return scanEvents(rows)
}

type rowQuerier interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

func getEvent(ctx context.Context, db rowQuerier, id string) (Event, error) {
	n, err := strconv.ParseInt(id, 10, 64)
	if err != nil || n < 0 {
		return Event{}, fmt.Errorf("invalid sse event id %q", id)
	}
	var event Event
	err = db.QueryRow(ctx, `
		SELECT id, version, origin, created_at, event_type, group_id::text, payload
		FROM sse_events WHERE id = $1`, n).Scan(
		&n, &event.Version, &event.Origin, &event.Time, &event.Type,
		&event.GroupID, &event.Payload,
	)
	if err != nil {
		return Event{}, err
	}
	event.ID = strconv.FormatInt(n, 10)
	return event, nil
}

// Watch listens for cross-instance event notifications. The listener is
// automatically re-established after a connection failure.
func (s *PostgresStore) Watch(ctx context.Context) (<-chan Event, error) {
	if s == nil || s.db == nil {
		return nil, fmt.Errorf("sse postgres store is not configured")
	}
	out := make(chan Event, 128)
	go func() {
		defer close(out)
		for ctx.Err() == nil {
			conn, err := s.db.Acquire(ctx)
			if err != nil {
				return
			}
			_, err = conn.Exec(ctx, "LISTEN "+postgresNotifyChannel)
			if err != nil {
				conn.Release()
				return
			}
			for ctx.Err() == nil {
				notification, waitErr := conn.Conn().WaitForNotification(ctx)
				if waitErr != nil {
					break
				}
				if s.takeOwn(notification.Payload) {
					continue
				}
				event, getErr := getEvent(ctx, conn, notification.Payload)
				if getErr != nil {
					if getErr == pgx.ErrNoRows {
						continue
					}
					break
				}
				select {
				case out <- event:
				case <-ctx.Done():
					conn.Release()
					return
				}
			}
			conn.Release()
			if ctx.Err() == nil {
				timer := time.NewTimer(time.Second)
				select {
				case <-timer.C:
				case <-ctx.Done():
					timer.Stop()
				}
			}
		}
	}()
	return out, nil
}

type rows interface {
	Next() bool
	Scan(...any) error
	Err() error
	Close()
}

func scanEvents(rows rows) ([]Event, error) {
	var events []Event
	for rows.Next() {
		var id int64
		var version int
		var event Event
		if err := rows.Scan(&id, &version, &event.Origin, &event.Time, &event.Type, &event.GroupID, &event.Payload); err != nil {
			return nil, err
		}
		event.ID = strconv.FormatInt(id, 10)
		event.Version = version
		events = append(events, event)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return events, nil
}
