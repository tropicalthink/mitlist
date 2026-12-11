package sse

import (
	"context"
	"encoding/json"
	"sync"
	"time"
)

// Event is a message broadcast to SSE subscribers.
type Event struct {
	// ID is a globally ordered, durable stream cursor. It is encoded as a
	// string on the wire so clients can persist it without numeric precision
	// loss (notably JavaScript's 53-bit integer limit).
	ID        string          `json:"id,omitempty"`
	Version   int             `json:"version,omitempty"`
	Origin    string          `json:"origin,omitempty"`
	Time      time.Time       `json:"time,omitempty"`
	Type      string          `json:"type"`
	GroupID   string          `json:"group_id"`
	Payload   json.RawMessage `json:"payload"`
	Transient bool            `json:"-"`
}

// EventSchemaVersion is the version of the JSON envelope, independent from
// the event ID cursor. Clients can use it to reject an envelope shape they do
// not understand while still treating IDs as opaque replay cursors.
const EventSchemaVersion = 1

// Store is the durable portion of the event stream. Implementations must
// return events ordered by their globally increasing ID and filter by group.
// The hub intentionally keeps this small so deployments can use PostgreSQL
// while tests and embedded callers can provide an in-memory implementation.
type Store interface {
	Append(ctx context.Context, event Event) (Event, error)
	ListAfter(ctx context.Context, groupID, afterID string, limit int) ([]Event, error)
}

// Watcher is implemented by stores that can fan events written by another
// process into this hub. It is deliberately optional so in-memory stores and
// existing embedders retain the original, local-only behavior.
type Watcher interface {
	Watch(ctx context.Context) (<-chan Event, error)
}

// Hub manages per-group SSE client channels and derives presence from them.
type Hub struct {
	mu          sync.RWMutex
	clients     map[string]map[chan []byte]client // groupID -> (client channel -> metadata)
	users       map[string]int                    // userID -> active connections
	ips         map[string]int                    // client IP -> active connections
	maxUser     int
	maxIP       int
	store       Store
	watchCancel context.CancelFunc
	watchDone   chan struct{}
	closeOnce   sync.Once
	closed      bool // guarded by mu
	seenMu      sync.Mutex
	seen        map[string]struct{}
	observersMu sync.RWMutex
	observers   []func(Event)
}

// OnPublish registers fn to be called with every event this process
// publishes, after it has been stored and fanned out. Events relayed from
// other processes are not observed, so each event is seen exactly once
// across a deployment. fn runs on the publisher's goroutine and must not
// block.
func (h *Hub) OnPublish(fn func(Event)) {
	h.observersMu.Lock()
	h.observers = append(h.observers, fn)
	h.observersMu.Unlock()
}

// These limits are deliberately small: an SSE stream is a long-lived
// connection, so a handful of streams is enough for a user while still
// preventing a single browser or address from exhausting the process.
const (
	DefaultMaxConnectionsPerUser = 8
	DefaultMaxConnectionsPerIP   = 32
)

type client struct {
	userID string
	ip     string
}

// SetStore enables durable IDs and replay for events published by this hub.
// It is safe to call before serving requests; changing stores while publishing
// is not supported.
func (h *Hub) SetStore(store Store) {
	if h.watchCancel != nil {
		h.watchCancel()
		h.watchCancel = nil
	}
	h.store = store
	watcher, ok := store.(Watcher)
	if !ok {
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	h.watchCancel = cancel
	h.watchDone = done
	go func() {
		defer close(done)
		ch, err := watcher.Watch(ctx)
		if err != nil {
			return
		}
		for {
			select {
			case <-ctx.Done():
				// The watcher closes ch once it has let go of what it holds
				// (PostgresStore: a pooled connection), which Close waits for.
				for range ch {
				}
				return
			case event, open := <-ch:
				if !open {
					return
				}
				h.deliver(event)
			}
		}
	}()
}

// Close ends every open event stream, refuses new ones, and stops relaying
// other instances' events, returning once the relay has released its
// database connection. The server calls it on shutdown: an open stream would
// keep the HTTP server from finishing, and the relay's connection would keep
// the database pool from closing. Safe to call more than once.
func (h *Hub) Close() {
	h.closeOnce.Do(func() {
		h.mu.Lock()
		h.closed = true
		for groupID, group := range h.clients {
			for ch := range group {
				close(ch)
			}
			delete(h.clients, groupID)
		}
		clear(h.users)
		clear(h.ips)
		h.mu.Unlock()
		if h.watchCancel != nil {
			h.watchCancel()
			<-h.watchDone
		}
	})
}

// HeadReader is implemented by stores that can say where the log stands.
type HeadReader interface {
	Head(ctx context.Context) (string, error)
}

// Head returns the newest event id in the durable log, "" without one. A
// stream that starts from it has a replay cursor before its first event.
func (h *Hub) Head(ctx context.Context) (string, error) {
	reader, ok := h.store.(HeadReader)
	if !ok {
		return "", nil
	}
	return reader.Head(ctx)
}

// Replay returns events after cursor for a group. A nil store simply reports
// no replay, preserving the behavior of lightweight/test deployments.
func (h *Hub) Replay(ctx context.Context, groupID, afterID string, limit int) ([]Event, error) {
	if h.store == nil || afterID == "" {
		return nil, nil
	}
	if limit <= 0 {
		limit = 1000
	}
	return h.store.ListAfter(ctx, groupID, afterID, limit)
}

// New creates a ready-to-use Hub.
func New() *Hub {
	return &Hub{
		clients: make(map[string]map[chan []byte]client),
		users:   make(map[string]int),
		ips:     make(map[string]int),
		maxUser: DefaultMaxConnectionsPerUser,
		maxIP:   DefaultMaxConnectionsPerIP,
		seen:    make(map[string]struct{}),
	}
}

// NewWithLimits creates a hub with explicit per-user and per-IP limits. A
// non-positive limit disables that dimension and is useful for trusted
// internal callers and focused tests.
func NewWithLimits(maxUser, maxIP int) *Hub {
	h := New()
	h.maxUser = maxUser
	h.maxIP = maxIP
	return h
}

// Subscribe registers a buffered channel for events on groupID, owned by userID.
// userID may be empty for anonymous connections; it only affects presence.
// The caller must call Unsubscribe when done to avoid leaks.
func (h *Hub) Subscribe(groupID, userID string) chan []byte {
	ch, _ := h.subscribe(groupID, userID, "", false)
	return ch
}

// TrySubscribe atomically checks and reserves a connection against the hub's
// per-user and per-IP limits. The returned boolean is false when either limit
// is exhausted. The caller must Unsubscribe an accepted channel exactly once.
func (h *Hub) TrySubscribe(groupID, userID, ip string) (chan []byte, bool) {
	return h.subscribe(groupID, userID, ip, true)
}

func (h *Hub) subscribe(groupID, userID, ip string, enforceLimits bool) (chan []byte, bool) {
	ch := make(chan []byte, 64)
	h.mu.Lock()
	if h.closed {
		// Shutting down: the stream ends as soon as it starts.
		h.mu.Unlock()
		close(ch)
		return ch, true
	}
	if enforceLimits {
		if userID != "" && h.maxUser > 0 && h.users[userID] >= h.maxUser {
			h.mu.Unlock()
			return nil, false
		}
		if ip != "" && h.maxIP > 0 && h.ips[ip] >= h.maxIP {
			h.mu.Unlock()
			return nil, false
		}
	}
	if h.clients[groupID] == nil {
		h.clients[groupID] = make(map[chan []byte]client)
	}
	h.clients[groupID][ch] = client{userID: userID, ip: ip}
	if userID != "" {
		h.users[userID]++
	}
	if ip != "" {
		h.ips[ip]++
	}
	h.mu.Unlock()
	return ch, true
}

// Unsubscribe removes and closes a client channel.
func (h *Hub) Unsubscribe(groupID string, ch chan []byte) {
	h.mu.Lock()
	removed := false
	if group, ok := h.clients[groupID]; ok {
		if c, exists := group[ch]; exists {
			removed = true
			delete(group, ch)
			if c.userID != "" {
				h.users[c.userID]--
				if h.users[c.userID] <= 0 {
					delete(h.users, c.userID)
				}
			}
			if c.ip != "" {
				h.ips[c.ip]--
				if h.ips[c.ip] <= 0 {
					delete(h.ips, c.ip)
				}
			}
		}
		if len(group) == 0 {
			delete(h.clients, groupID)
		}
	}
	h.mu.Unlock()
	// Be idempotent. A handler can race request cancellation with a write
	// failure; only the goroutine that actually removed the channel may close
	// it, avoiding a double-close panic and leaked counters.
	if removed {
		close(ch)
	}
}

// Publish sends an event to every subscriber for groupID.
// Slow subscribers are skipped (channel full) to prevent head-of-line blocking.
//
// The read lock is held across the send loop so a concurrent Unsubscribe cannot
// close a channel mid-send (which would panic). Sends are non-blocking, so the
// lock is held only briefly.
func (h *Hub) Publish(groupID string, event Event) {
	if event.GroupID == "" {
		event.GroupID = groupID
	}
	h.PublishMany([]Event{event})
}

// BatchAppender is implemented by stores that can persist several events in
// one write (PostgresStore: one INSERT, so one commit).
type BatchAppender interface {
	AppendMany(ctx context.Context, events []Event) ([]Event, error)
}

// PublishMany publishes events in order, as Publish publishes each, storing
// them in one write when the store can. Each event needs its GroupID.
func (h *Hub) PublishMany(events []Event) {
	for i := range events {
		if events[i].Version == 0 {
			events[i].Version = EventSchemaVersion
		}
	}
	if h.store != nil {
		// Existing service hooks do not return an error from Publish. Persist
		// before fan-out so every event delivered with a cursor is replayable;
		// a database outage does not prevent legacy in-process subscribers from
		// receiving the update.
		h.persist(events)
	}
	for _, event := range events {
		h.deliver(event)
		h.observersMu.RLock()
		observers := h.observers
		h.observersMu.RUnlock()
		for _, fn := range observers {
			fn(event)
		}
	}
}

// persist stores the events that are not transient, replacing each with its
// stored copy (id, version, origin, time). One that fails to store goes out
// as it is.
func (h *Hub) persist(events []Event) {
	var durable []int
	for i := range events {
		if !events[i].Transient {
			durable = append(durable, i)
		}
	}
	if batch, ok := h.store.(BatchAppender); ok && len(durable) > 1 {
		pending := make([]Event, len(durable))
		for j, i := range durable {
			pending[j] = events[i]
		}
		if stored, err := batch.AppendMany(context.Background(), pending); err == nil {
			for j, i := range durable {
				events[i] = stored[j]
			}
		}
		return
	}
	for _, i := range durable {
		if stored, err := h.store.Append(context.Background(), events[i]); err == nil {
			events[i] = stored
		}
	}
}

// deliver fans an already persisted event to local subscribers. IDs are
// deduplicated because PostgreSQL NOTIFY also wakes the process that inserted
// a row; without this guard that process would deliver its own event twice.
func (h *Hub) deliver(event Event) {
	data, err := json.Marshal(event)
	if err != nil {
		return
	}
	if event.ID != "" {
		h.seenMu.Lock()
		if _, exists := h.seen[event.ID]; exists {
			h.seenMu.Unlock()
			return
		}
		h.seen[event.ID] = struct{}{}
		// Keep this bounded for long-running processes. A missed old ID is
		// harmless: it can only cause a duplicate after a reconnect, and the
		// client-side cursor still makes replay correct.
		if len(h.seen) > 8192 {
			for id := range h.seen {
				delete(h.seen, id)
				break
			}
		}
		h.seenMu.Unlock()
	}

	h.mu.RLock()
	defer h.mu.RUnlock()
	for ch := range h.clients[event.GroupID] {
		select {
		case ch <- data:
		default:
		}
	}
}

// OnlineUserIDs returns the distinct set of user IDs with at least one active
// connection to groupID. Order is not guaranteed.
func (h *Hub) OnlineUserIDs(groupID string) []string {
	h.mu.RLock()
	defer h.mu.RUnlock()
	seen := make(map[string]struct{})
	for _, c := range h.clients[groupID] {
		if uid := c.userID; uid != "" {
			seen[uid] = struct{}{}
		}
	}
	ids := make([]string, 0, len(seen))
	for uid := range seen {
		ids = append(ids, uid)
	}
	return ids
}

// PresenceEvent builds the current "presence:state" event for groupID. It is
// the single source of truth for the presence wire shape ({"user_ids":[...]}),
// used both for broadcasting and for the per-connection re-sync in the handler.
func (h *Hub) PresenceEvent(groupID string) (Event, error) {
	payload, err := json.Marshal(map[string][]string{"user_ids": h.OnlineUserIDs(groupID)})
	if err != nil {
		return Event{}, err
	}
	return Event{Type: "presence:state", GroupID: groupID, Payload: payload, Transient: true}, nil
}

// BroadcastPresence publishes the current set of online user IDs to every
// subscriber of groupID as a `presence:state` event. Call it after a client
// subscribes or unsubscribes so every viewer sees who is currently on the board.
func (h *Hub) BroadcastPresence(groupID string) {
	ev, err := h.PresenceEvent(groupID)
	if err != nil {
		return
	}
	h.Publish(groupID, ev)
}
