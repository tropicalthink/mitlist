package sse

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/trip"
)

const postgresNotifyChannel = "mitlist_sse_events"

// postgresPresenceChannel carries each node's online users for a group to
// the other nodes. Nothing about presence is written to a table.
const postgresPresenceChannel = "mitlist_sse_presence"

// postgresShoppingChannel carries the shopping trips said to each node to
// the other nodes. Nothing about them is written to a table.
const postgresShoppingChannel = "mitlist_sse_shopping"

type shoppingReport struct {
	Origin  string       `json:"origin"`
	GroupID string       `json:"group_id"`
	Trip    ShoppingTrip `json:"trip"`
}

type presenceReport struct {
	Origin  string   `json:"origin"`
	GroupID string   `json:"group_id"`
	UserIDs []string `json:"user_ids"`
}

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
	// does not read them back. A notification can arrive before its Append has
	// noted the id; that event is read, and the hub delivers each id once.
	ownMu sync.Mutex
	own   map[int64]struct{}
}

// noteOwn remembers ids this store wrote.
func (s *PostgresStore) noteOwn(ids ...int64) {
	s.ownMu.Lock()
	defer s.ownMu.Unlock()
	for _, id := range ids {
		s.noteOwnLocked(id)
	}
}

// noteOwnLocked remembers an id this store wrote (bounded: an id whose
// notification never arrives is dropped eventually, and costs one read).
func (s *PostgresStore) noteOwnLocked(id int64) {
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

// takeOwn reports whether the event id is noted as one this store wrote.
func (s *PostgresStore) takeOwn(id int64) bool {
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

// Keep stores event as part of the caller's transaction.
func (s *PostgresStore) Keep(event *Event) trip.Statement {
	return trip.Statement{SQL: `
		INSERT INTO sse_events (group_id, event_type, payload, origin)
		VALUES ($1, $2, $3::jsonb, $4)
		RETURNING id, version, origin, created_at`,
		Args: []any{event.GroupID, event.Type, []byte(event.Payload), s.origin},
		Scan: func(row pgx.Row) error {
			var id int64
			if err := row.Scan(&id, &event.Version, &event.Origin, &event.Time); err != nil {
				return err
			}
			s.noteOwn(id)
			event.ID = strconv.FormatInt(id, 10)
			return nil
		}}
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
	var ids []int64
	defer func() { s.noteOwn(ids...) }()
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
		ids = append(ids, row.id)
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

// mostReported is how many online users of a group a report holds: Postgres
// refuses a notification of 8,000 bytes, and all of its statement with it.
const mostReported = 195

// SharePresence tells the other nodes which users are online on this one in
// each group; an empty list says none are. All of it is one statement: with
// one each, every household with an open app cost a transaction every ten
// seconds, whether anything had changed or not.
func (s *PostgresStore) SharePresence(ctx context.Context, online map[string][]string) error {
	if s == nil || s.db == nil {
		return fmt.Errorf("sse postgres store is not configured")
	}
	reports := make([]string, 0, len(online))
	for groupID, userIDs := range online {
		if len(userIDs) > mostReported {
			userIDs = userIDs[:mostReported]
		}
		payload, err := json.Marshal(presenceReport{Origin: s.origin, GroupID: groupID, UserIDs: nonNil(userIDs)})
		if err != nil {
			return err
		}
		reports = append(reports, string(payload))
	}
	_, err := s.db.Exec(ctx, `SELECT count(pg_notify($1, report)) FROM unnest($2::text[]) AS report`, postgresPresenceChannel, reports)
	return err
}

// ShareShopping tells the other nodes about a trip said to this one.
func (s *PostgresStore) ShareShopping(ctx context.Context, groupID string, trip ShoppingTrip) error {
	if s == nil || s.db == nil {
		return fmt.Errorf("sse postgres store is not configured")
	}
	payload, err := json.Marshal(shoppingReport{Origin: s.origin, GroupID: groupID, Trip: trip})
	if err != nil {
		return err
	}
	_, err = s.db.Exec(ctx, `SELECT pg_notify($1, $2)`, postgresShoppingChannel, string(payload))
	return err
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

// ListRecent returns the newest events of a group stored within the last
// `within` and not before notBefore, oldest first. It reads the group's
// newest rows from its index and no more than limit of them, however long the
// household's log is.
func (s *PostgresStore) ListRecent(ctx context.Context, groupID string, within time.Duration, notBefore time.Time, limit int) ([]Event, error) {
	if s == nil || s.db == nil {
		return nil, fmt.Errorf("sse postgres store is not configured")
	}
	if limit <= 0 {
		limit = 500
	}
	rows, err := s.db.Query(ctx, `
		SELECT id, version, origin, created_at, event_type, group_id, payload
		FROM (
			SELECT id, version, origin, created_at, event_type, group_id::text AS group_id, payload
			FROM sse_events
			WHERE group_id = $1
			ORDER BY id DESC
			LIMIT $4
		) newest
		WHERE created_at > NOW() - make_interval(secs => $2) AND created_at >= $3
		ORDER BY id ASC`, groupID, within.Seconds(), notBefore, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return scanEvents(rows)
}

// ListUpTo returns the newest events of a group up to cursor, stored in the
// last `within` before the event the cursor names (of any household) and not
// before notBefore, oldest first.
func (s *PostgresStore) ListUpTo(ctx context.Context, groupID, cursor string, within time.Duration, notBefore time.Time, limit int) ([]Event, error) {
	if s == nil || s.db == nil {
		return nil, fmt.Errorf("sse postgres store is not configured")
	}
	last, err := strconv.ParseInt(cursor, 10, 64)
	if err != nil || last < 0 {
		return nil, fmt.Errorf("invalid sse cursor %q", cursor)
	}
	if limit <= 0 {
		limit = 500
	}
	rows, err := s.db.Query(ctx, `
		SELECT id, version, origin, created_at, event_type, group_id, payload
		FROM (
			SELECT id, version, origin, created_at, event_type, group_id::text AS group_id, payload
			FROM sse_events
			WHERE group_id = $1 AND id <= $2
			ORDER BY id DESC
			LIMIT $5
		) newest
		WHERE created_at > (SELECT created_at FROM sse_events WHERE id = $2) - make_interval(secs => $3)
			AND created_at >= $4
		ORDER BY id ASC`, groupID, last, within.Seconds(), notBefore, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return scanEvents(rows)
}

// Watch listens for cross-instance event notifications. The listener is
// re-established after a connection failure, retrying for as long as ctx
// lives: a relay that gave up would leave this process's streams without the
// other instances' events until a restart, and their keep-alives would hide
// it from the clients. After a lost connection it reads every event written
// since from the log, since a NOTIFY sent while nobody listened is gone.
func (s *PostgresStore) Watch(ctx context.Context) (<-chan Event, error) {
	if s == nil || s.db == nil {
		return nil, fmt.Errorf("sse postgres store is not configured")
	}
	out := make(chan Event, 128)
	go func() {
		defer close(out)
		// The newest event handed on, or the log's head when listening began.
		last := int64(-1)
		wait := time.Second
		for ctx.Err() == nil {
			listened := false
			_ = safego.Run("listen for live events", func() { listened = s.listen(ctx, out, &last) })
			if listened {
				wait = time.Second
			} else if wait < 30*time.Second {
				wait *= 2
			}
			timer := time.NewTimer(wait)
			select {
			case <-timer.C:
			case <-ctx.Done():
				timer.Stop()
			}
		}
	}()
	return out, nil
}

// listenOverlap is how many ids are read again after a lost connection: more
// than are ever being saved at one time.
const listenOverlap = 1000

// listen holds one LISTEN connection until it fails or ctx ends, handing on
// every event it hears of, after the ones written since *last. It reports
// whether it got as far as listening. The connection is closed, never handed
// back to the pool: a session still listening would buffer every
// notification of the cluster for whoever got it next.
func (s *PostgresStore) listen(ctx context.Context, out chan<- Event, last *int64) bool {
	conn, err := s.db.Acquire(ctx)
	if err != nil {
		return false
	}
	defer func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), time.Second)
		defer cancel()
		_ = conn.Hijack().Close(closeCtx)
	}()
	if _, err := conn.Exec(ctx, "LISTEN "+postgresNotifyChannel); err != nil {
		return false
	}
	if _, err := conn.Exec(ctx, "LISTEN "+postgresPresenceChannel); err != nil {
		return false
	}
	if _, err := conn.Exec(ctx, "LISTEN "+postgresShoppingChannel); err != nil {
		return false
	}
	if *last < 0 {
		if err := conn.QueryRow(ctx, `SELECT COALESCE(MAX(id), 0) FROM sse_events`).Scan(last); err != nil {
			return true
		}
	} else {
		// Ids are handed out before their rows are saved, so one just below
		// *last may have been saved after it. The hub delivers each id once.
		*last = max(0, *last-listenOverlap)
		for {
			rows, err := conn.Query(ctx, `
				SELECT id, version, origin, created_at, event_type, group_id::text, payload
				FROM sse_events WHERE id > $1 ORDER BY id ASC LIMIT 1000`, *last)
			if err != nil {
				return true
			}
			missed, err := scanEvents(rows)
			rows.Close()
			if err != nil {
				return true
			}
			for _, event := range missed {
				if id, perr := strconv.ParseInt(event.ID, 10, 64); perr == nil && s.takeOwn(id) {
					*last = max(*last, id)
					continue
				}
				if !send(ctx, out, event, last) {
					return true
				}
			}
			if len(missed) < 1000 {
				break
			}
		}
	}
	for ctx.Err() == nil {
		notification, err := conn.Conn().WaitForNotification(ctx)
		if err != nil {
			return true
		}
		// What came in while the last events were read goes with it: with one
		// read each, a busy moment left this node ever further behind the
		// others, and an app that changed nodes then missed what was waiting.
		var ids []int64
		for {
			if relayed, ok := s.report(notification); ok {
				select {
				case out <- relayed:
				case <-ctx.Done():
					return true
				}
			} else if id, perr := strconv.ParseInt(notification.Payload, 10, 64); perr == nil && notification.Channel == postgresNotifyChannel {
				// This process already handed its own events to its streams.
				if s.takeOwn(id) {
					*last = max(*last, id)
				} else {
					ids = append(ids, id)
				}
			}
			if len(ids) == relayBatch {
				break
			}
			if notification, err = conn.Conn().WaitForNotification(received); err != nil {
				break
			}
		}
		if len(ids) == 0 {
			continue
		}
		rows, err := conn.Query(ctx, `
			SELECT id, version, origin, created_at, event_type, group_id::text, payload
			FROM sse_events WHERE id = ANY($1) ORDER BY id ASC`, ids)
		if err != nil {
			return true
		}
		events, err := scanEvents(rows)
		rows.Close()
		if err != nil {
			return true
		}
		for _, event := range events {
			if !send(ctx, out, event, last) {
				return true
			}
		}
	}
	return true
}

// relayBatch is how many events of the other nodes are read at once.
const relayBatch = 500

// received is a context that is over: waiting with it takes only the
// notifications that are here already, and leaves the connection alone.
var received = func() context.Context {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	return ctx
}()

// report reads another node's word on who is online or shopping there; false
// for this node's own and for anything else.
func (s *PostgresStore) report(notification *pgconn.Notification) (Event, bool) {
	switch notification.Channel {
	case postgresPresenceChannel:
		if strings.HasPrefix(notification.Payload, `{"origin":"`+s.origin+`"`) {
			return Event{}, false // its own, which come back with every heartbeat
		}
		var report presenceReport
		if json.Unmarshal([]byte(notification.Payload), &report) != nil || report.Origin == s.origin {
			return Event{}, false
		}
		userIDs, _ := json.Marshal(report.UserIDs)
		return Event{Type: NodePresenceType, Origin: report.Origin, GroupID: report.GroupID, Payload: userIDs, Transient: true}, true
	case postgresShoppingChannel:
		var report shoppingReport
		if json.Unmarshal([]byte(notification.Payload), &report) != nil || report.Origin == s.origin {
			return Event{}, false
		}
		trip, _ := json.Marshal(report.Trip)
		return Event{Type: NodeShoppingType, Origin: report.Origin, GroupID: report.GroupID, Payload: trip, Transient: true}, true
	}
	return Event{}, false
}

// send hands event on and moves *last past it; false once ctx has ended.
func send(ctx context.Context, out chan<- Event, event Event, last *int64) bool {
	select {
	case out <- event:
	case <-ctx.Done():
		return false
	}
	if id, err := strconv.ParseInt(event.ID, 10, 64); err == nil && id > *last {
		*last = id
	}
	return true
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
