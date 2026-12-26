package sse

import (
	"context"
	"encoding/json"
	"errors"
	"maps"
	"slices"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// Event is a message broadcast to SSE subscribers.
type Event struct {
	// ID is a globally ordered, durable stream cursor. It is encoded as a
	// string on the wire so clients can persist it without numeric precision
	// loss (notably JavaScript's 53-bit integer limit).
	ID      string          `json:"id,omitempty"`
	Version int             `json:"version,omitempty"`
	Origin  string          `json:"origin,omitempty"`
	Time    time.Time       `json:"time,omitempty"`
	Type    string          `json:"type"`
	GroupID string          `json:"group_id"`
	Payload json.RawMessage `json:"payload"`
	// Contents is what the event is about as it is while it is sent, for the
	// apps that can take it from there instead of asking (SetDescriber). It is
	// never stored: the log keeps what changed, not what people wrote.
	Contents  any  `json:"contents,omitempty"`
	Transient bool `json:"-"`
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

// Keeper is implemented by stores that can store an event within the
// transaction of the change it tells of.
type Keeper interface {
	// Keep stores event and completes it with what the store gave it.
	Keep(event *Event) trip.Statement
}

// PresenceSharer is implemented by stores that tell the other API nodes who
// is online on this one. Such a store's Watch also yields the other nodes'
// reports, as NodePresenceType events whose Payload is their user ids.
type PresenceSharer interface {
	// SharePresence tells of every group in online at once.
	SharePresence(ctx context.Context, online map[string][]string) error
}

// NodePresenceType marks a Watch event carrying another node's online users
// for a group. It is never stored or sent to a stream.
const NodePresenceType = "presence:node"

// DefaultPresenceEvery is how often a node repeats its online users to the
// other nodes. They forget a node that has not reported for three of these,
// so one that dies leaves no one shown as here for long.
const DefaultPresenceEvery = 10 * time.Second

type nodePresence struct {
	userIDs []string
	expires time.Time
}

// Hub manages per-group SSE client channels and derives presence from them.
type Hub struct {
	mu      sync.RWMutex
	clients map[string]map[Listener]client     // groupID -> (open stream -> metadata)
	users   map[string]int                     // userID -> active connections
	ips     map[string]int                     // client IP -> active connections
	nodes   map[string]map[string]nodePresence // groupID -> other node's origin -> its online users
	// presenceDirty holds the groups whose online users changed here since
	// they were last shared; nil while the store shares no presence.
	presenceDirty map[string]struct{}
	presenceKick  chan struct{}
	presenceEvery time.Duration
	maxUser       int
	maxIP         int
	store         Store
	watchCancel   context.CancelFunc
	background    sync.WaitGroup
	closeOnce     sync.Once
	closed        bool // guarded by mu
	seenMu        sync.Mutex
	seen          map[string]struct{}
	seenOrder     []string // the ids in seen, oldest at seenNext once full
	seenNext      int
	// storing counts the batches storeLater is still trying to store.
	storing atomic.Int32
	// outbox is what was published and is not stored yet; posting says a
	// goroutine is at it.
	outboxMu    sync.Mutex
	outbox      []outgoing
	posting     bool
	observersMu sync.RWMutex
	observers   []func(Event)
	describer   Describer
	// shopping is who is on a shopping trip in each household (shopping.go).
	shopping *shoppingBoard
	// sharing tells the other nodes of the trips said to this one.
	sharing safego.Lanes
	// shown is each household's online users as its streams last saw them,
	// what the next presence delta is counted from. Guarded by mu.
	shown map[string]map[string]struct{}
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

// Describer sets the Contents of the events it knows how to, which are in the
// order they are sent in.
type Describer func(ctx context.Context, events []*Event) error

// SetDescriber has describe complete events on their way to open apps. It is
// called before serving requests.
func (h *Hub) SetDescriber(describe Describer) { h.describer = describe }

// Describe completes the events that anyone but the app that made the change
// hears of: listening says who has a stream open there (heardBeside). When it
// cannot be done the events go out as they are, and the apps ask.
func (h *Hub) Describe(ctx context.Context, events []Event, listening func(groupID, writer string) bool) {
	if h.describer == nil {
		return
	}
	var heard []*Event
	for i := range events {
		if e := &events[i]; !e.Transient && listening(e.GroupID, writer(e)) {
			heard = append(heard, e)
		}
	}
	if len(heard) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(ctx, persistTimeout)
	defer cancel()
	if err := h.describer(ctx, heard); err != nil {
		for _, e := range heard {
			e.Contents = nil
		}
	}
}

// writer is the app that made the change event tells of, if it said so.
func writer(event *Event) string {
	var by struct {
		ClientID string `json:"client_id"`
	}
	_ = json.Unmarshal(event.Payload, &by)
	return by.ClientID
}

// heardBeside reports whether anyone has groupID open here in another app
// than writer, which shows its own change already.
func (h *Hub) heardBeside(groupID, writer string) bool {
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, c := range h.clients[groupID] {
		if !c.unseen && (writer == "" || c.app != writer) {
			return true
		}
	}
	return false
}

// These limits are deliberately small: an SSE stream is a long-lived
// connection, so a handful of streams is enough for a user while still
// preventing a single browser or address from exhausting the process.
const (
	DefaultMaxConnectionsPerUser = 8
	// An address is a dormitory's wifi or a phone carrier's shared one, with
	// one stream per open app; the limit per user holds a single account.
	DefaultMaxConnectionsPerIP = 512
)

// streamBuffer is how many frames a stream may lag behind: more than one
// batch of list changes (100 ops) publishes at once.
const streamBuffer = 256

// seenLimit is how many event ids are remembered to deliver each once.
const seenLimit = 8192

type client struct {
	userID string
	ip     string
	// presenceDelta: the stream takes who came or went (PresenceDeltaType)
	// instead of everyone online on every change.
	presenceDelta bool
	// unseen: the stream is not its person being here (an integration).
	unseen bool
	// app is the install that listens (SubscribeOptions.App).
	app string
}

// SubscribeOptions are what a stream asked for when it opened.
type SubscribeOptions struct {
	// PresenceDelta: send PresenceDeltaType events instead of the whole
	// "presence:state" on every change. An app that asks for it gets the
	// whole state once when it connects (the handler sends it).
	PresenceDelta bool
	// Unseen: the stream is not its person being here, as an integration
	// listening for the household's changes is not; it counts toward the
	// person's stream limit but not toward who is online.
	Unseen bool
	// App is the client id the app names its own changes with.
	App string
}

// PresenceDeltaType carries who came online and who went since the last
// presence the household's streams were shown: {"joined":[...],"left":[...]}.
// With hundreds online the whole list on every open and close cost every
// stream the square of the people online.
const PresenceDeltaType = "presence:delta"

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
	h.watchCancel = cancel
	if sharer, ok := store.(PresenceSharer); ok {
		h.mu.Lock()
		h.presenceDirty = make(map[string]struct{})
		for groupID := range h.clients {
			h.presenceDirty[groupID] = struct{}{}
		}
		h.mu.Unlock()
		h.background.Go(func() {
			for ctx.Err() == nil {
				_ = safego.Run("share who is online", func() { h.sharePresence(ctx, sharer) })
			}
		})
	}
	h.background.Go(func() {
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
				// What is here already goes with it, and is described at once.
				events := []Event{event}
				for more := true; more && len(events) < relayBatch; {
					select {
					case event, open = <-ch:
						if more = open; open {
							events = append(events, event)
						}
					default:
						more = false
					}
				}
				_ = safego.Run("describe live events", func() { h.Describe(ctx, events, h.heardBeside) })
				for _, event := range events {
					_ = safego.Run("relay a live event", func() {
						switch event.Type {
						case NodePresenceType:
							h.applyNodePresence(event)
						case NodeShoppingType:
							h.applyNodeShopping(event)
						default:
							h.deliver(event)
						}
					})
				}
			}
		}
	})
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
			for l := range group {
				l.End()
			}
			delete(h.clients, groupID)
		}
		clear(h.users)
		clear(h.ips)
		h.mu.Unlock()
		if h.watchCancel != nil {
			h.watchCancel()
			h.background.Wait()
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

// RecentReader is implemented by stores that can say what a household's log
// holds of the last moments.
type RecentReader interface {
	// ListRecent returns the newest events of a group, oldest first: those
	// stored within the last `within` and not before notBefore, limit at most.
	ListRecent(ctx context.Context, groupID string, within time.Duration, notBefore time.Time, limit int) ([]Event, error)
	// ListUpTo returns the newest events of a group up to a cursor, its own
	// event among them, oldest first: those stored in the last `within`
	// before it and not before notBefore, limit at most.
	ListUpTo(ctx context.Context, groupID, cursor string, within time.Duration, notBefore time.Time, limit int) ([]Event, error)
}

// Recent returns what a group's log holds of the last moments, nothing
// without a store that can say.
func (h *Hub) Recent(ctx context.Context, groupID string, within time.Duration, notBefore time.Time, limit int) ([]Event, error) {
	reader, ok := h.store.(RecentReader)
	if !ok || within <= 0 {
		return nil, nil
	}
	return reader.ListRecent(ctx, groupID, within, notBefore, limit)
}

// UpTo returns what a group's log holds of the moments up to cursor, nothing
// without a store that can say. An app whose stream ended at cursor
// may not have heard all of it: an id is handed out before its row is saved,
// and an event of the other node takes a moment longer to come than one of
// its own, so a later id can reach an app first.
func (h *Hub) UpTo(ctx context.Context, groupID, cursor string, within time.Duration, notBefore time.Time, limit int) ([]Event, error) {
	reader, ok := h.store.(RecentReader)
	if !ok || within <= 0 || cursor == "" {
		return nil, nil
	}
	return reader.ListUpTo(ctx, groupID, cursor, within, notBefore, limit)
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
		clients:       make(map[string]map[Listener]client),
		users:         make(map[string]int),
		ips:           make(map[string]int),
		nodes:         make(map[string]map[string]nodePresence),
		presenceKick:  make(chan struct{}, 1),
		presenceEvery: DefaultPresenceEvery,
		maxUser:       DefaultMaxConnectionsPerUser,
		maxIP:         DefaultMaxConnectionsPerIP,
		seen:          make(map[string]struct{}),
		shopping:      newShoppingBoard(),
		shown:         make(map[string]map[string]struct{}),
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

// Listener is an open stream's end of the hub. The hub calls it while it holds
// its lock, so neither may wait for anything.
type Listener interface {
	// Hear takes a frame. False says that it is too far behind to: skipping a
	// frame would lose the event for good, as the next one moves the app's
	// cursor past it, so the hub ends the listener instead, and the app
	// connects again and is replayed what it missed.
	Hear(*Frame) bool
	// End is the last the hub says: the listener left, or was ended.
	End()
}

// Frame is an event as the streams send it, made once for all of them.
type Frame struct {
	ID, Type string
	// Former is whose membership the event ends, if it ends one.
	Former string
	// Wire is what goes over the wire: "id: 12\ndata: {...}\n\n".
	Wire []byte
	// JSON is the event itself, a part of Wire.
	JSON []byte
	// Thin is Wire without the event's contents, for the streams of
	// connections: they read what their scopes let them.
	Thin []byte
}

// NewFrame makes event's frame. Transient events and those of old servers
// have no id; clients skip the line they do not know.
func NewFrame(event Event) (*Frame, error) {
	data, err := json.Marshal(event)
	if err != nil {
		return nil, err
	}
	f := &Frame{ID: event.ID, Type: event.Type}
	f.Wire = make([]byte, 0, len(data)+len(event.ID)+16)
	if event.ID != "" {
		f.Wire = append(append(append(f.Wire, "id: "...), event.ID...), '\n')
	}
	f.Wire = append(append(f.Wire, "data: "...), data...)
	f.JSON = f.Wire[len(f.Wire)-len(data):]
	f.Wire = append(f.Wire, "\n\n"...)
	f.Thin = f.Wire
	if event.Contents != nil {
		event.Contents = nil
		thin, err := NewFrame(event)
		if err != nil {
			return nil, err
		}
		f.Thin = thin.Wire
	}
	if event.Type == "member:removed" || event.Type == "member:left" {
		f.Former = formerMember(event)
	}
	return f, nil
}

func formerMember(event Event) string {
	var left struct {
		UserID string `json:"user_id"`
	}
	_ = json.Unmarshal(event.Payload, &left)
	return left.UserID
}

// channel is the listener of Subscribe: it hands on the events themselves.
type channel chan []byte

func (c channel) Hear(f *Frame) bool {
	select {
	case c <- f.JSON:
		return true
	default:
		return false
	}
}

func (c channel) End() { close(c) }

// Subscribe registers a buffered channel for events on groupID, owned by userID.
// userID may be empty for anonymous connections; it only affects presence.
// The caller must call Unsubscribe when done to avoid leaks.
func (h *Hub) Subscribe(groupID, userID string) chan []byte {
	return h.SubscribeWith(groupID, userID, SubscribeOptions{})
}

// SubscribeWith is Subscribe for a stream that asked for opts.
func (h *Hub) SubscribeWith(groupID, userID string, opts SubscribeOptions) chan []byte {
	ch := make(channel, streamBuffer)
	h.join(groupID, userID, "", false, opts, ch)
	return ch
}

// TrySubscribe atomically checks and reserves a connection against the hub's
// per-user and per-IP limits. The returned boolean is false when either limit
// is exhausted. The caller must Unsubscribe an accepted channel exactly once.
func (h *Hub) TrySubscribe(groupID, userID, ip string) (chan []byte, bool) {
	ch := make(channel, streamBuffer)
	if !h.Join(groupID, userID, ip, SubscribeOptions{}, ch) {
		return nil, false
	}
	return ch, true
}

// Unsubscribe removes and closes a client channel.
func (h *Hub) Unsubscribe(groupID string, ch chan []byte) { h.Leave(groupID, channel(ch)) }

// Join has l hear groupID's events until it leaves, or is ended. It is
// refused, with false, when userID or ip has as many streams open as they
// may. One accepted must Leave.
func (h *Hub) Join(groupID, userID, ip string, opts SubscribeOptions, l Listener) bool {
	return h.join(groupID, userID, ip, true, opts, l)
}

func (h *Hub) join(groupID, userID, ip string, enforceLimits bool, opts SubscribeOptions, l Listener) bool {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.closed {
		// Shutting down: the stream ends as soon as it starts.
		l.End()
		return true
	}
	if enforceLimits {
		if userID != "" && h.maxUser > 0 && h.users[userID] >= h.maxUser {
			return false
		}
		if ip != "" && h.maxIP > 0 && h.ips[ip] >= h.maxIP {
			return false
		}
	}
	if h.clients[groupID] == nil {
		h.clients[groupID] = make(map[Listener]client)
	}
	h.clients[groupID][l] = client{userID: userID, ip: ip, presenceDelta: opts.PresenceDelta, unseen: opts.Unseen, app: opts.App}
	if userID != "" {
		h.users[userID]++
		h.presenceChangedLocked(groupID)
	}
	if ip != "" {
		h.ips[ip]++
	}
	return true
}

// Leave takes l out of groupID and ends it; one that is out already is left
// alone.
func (h *Hub) Leave(groupID string, l Listener) {
	h.mu.Lock()
	defer h.mu.Unlock()
	group := h.clients[groupID]
	c, here := group[l]
	if !here {
		return
	}
	delete(group, l)
	if c.userID != "" {
		h.users[c.userID]--
		if h.users[c.userID] <= 0 {
			delete(h.users, c.userID)
		}
		h.presenceChangedLocked(groupID)
	}
	if c.ip != "" {
		h.ips[c.ip]--
		if h.ips[c.ip] <= 0 {
			delete(h.ips, c.ip)
		}
	}
	if len(group) == 0 {
		delete(h.clients, groupID)
		delete(h.shown, groupID)
	}
	l.End()
}

// Publish sends an event to every subscriber for groupID.
// A subscriber that lags too far behind is ended rather than waited for (see
// deliver).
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

// Along is for news that takes someone's access away: save stores event with
// the change it tells of, so that neither is ever there without the other,
// and tell publishes it once that is saved.
func (h *Hub) Along(event Event) (save []trip.Statement, tell func()) {
	kept := &event
	if store, ok := h.store.(Keeper); ok {
		save = []trip.Statement{store.Keep(kept)}
	}
	return save, func() { h.Publish(kept.GroupID, *kept) }
}

// BatchAppender is implemented by stores that can persist several events in
// one write (PostgresStore: one INSERT, so one commit).
type BatchAppender interface {
	AppendMany(ctx context.Context, events []Event) ([]Event, error)
}

// PublishMany publishes events in order, as Publish publishes each, storing
// them in one write when the store can. Each event needs its GroupID.
//
// With a store it returns before they are stored: whoever made the change
// need not wait for its news to be saved. One line (outbox) keeps every
// event of this process in the order it was published, and what gathers
// while one write is under way goes in the next. The exception is news that
// takes someone's access away, which is out when PublishMany returns.
func (h *Hub) PublishMany(events []Event) {
	if len(events) == 0 {
		return
	}
	if h.store == nil {
		h.publish(events)
		return
	}
	waiting := h.post(outgoing{events: slices.Clone(events)})
	if waiting > maxOutbox || slices.ContainsFunc(events, endsAccess) {
		h.Flush(persistTimeout)
	}
}

// outgoing is one publish on its way out; done, if set, is closed when
// everything before it and it are out.
type outgoing struct {
	events []Event
	done   chan struct{}
}

// maxOutbox is how many publishes may wait to be stored; past that, the
// next waits for them.
const maxOutbox = 2048

// post puts out in line and says how long the line is.
func (h *Hub) post(out outgoing) int {
	h.outboxMu.Lock()
	h.outbox = append(h.outbox, out)
	waiting := len(h.outbox)
	start := !h.posting
	h.posting = true
	h.outboxMu.Unlock()
	if start {
		safego.Go("publish live events", h.publishOutbox)
	}
	return waiting
}

// endsAccess reports whether event is what ends the streams of someone who
// is no longer in the household.
func endsAccess(event Event) bool {
	return event.Type == "member:removed" || event.Type == "member:left" || event.Type == "group:deleted"
}

// Flush waits, up to limit, until every event published so far is out.
func (h *Hub) Flush(limit time.Duration) {
	done := make(chan struct{})
	h.post(outgoing{done: done})
	select {
	case <-done:
	case <-time.After(limit):
	}
}

func (h *Hub) publishOutbox() {
	for {
		h.outboxMu.Lock()
		line := h.outbox
		h.outbox = nil
		h.posting = len(line) > 0
		h.outboxMu.Unlock()
		if len(line) == 0 {
			return
		}
		var events []Event
		send := func() {
			batch := events
			events = nil
			if len(batch) > 0 {
				_ = safego.Run("publish live events", func() { h.publish(batch) })
			}
		}
		for _, out := range line {
			if len(events) > 0 && len(events)+len(out.events) > maxStored {
				send()
			}
			events = append(events, out.events...)
			if out.done != nil {
				send()
				close(out.done)
			}
		}
		send()
	}
}

// maxStored is how many events go in one write.
const maxStored = 500

func (h *Hub) publish(events []Event) {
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
	h.Describe(context.Background(), events, h.heardBeside)
	for _, event := range events {
		h.deliver(event)
		h.observersMu.RLock()
		observers := h.observers
		h.observersMu.RUnlock()
		for _, fn := range observers {
			fn(event)
		}
		h.endShoppingOfFormerMember(event)
		h.forgetShoppingOfDeletedGroup(event)
	}
}

// forgetShoppingOfDeletedGroup drops the trips in a household the event
// deletes, here and on the other nodes. The other nodes are told each trip's
// end directly: the event itself cannot reach them, as the household's row
// it would be stored against (sse_events.group_id) is already gone.
func (h *Hub) forgetShoppingOfDeletedGroup(event Event) {
	if event.Type != "group:deleted" {
		return
	}
	for _, userID := range h.shopping.dropGroup(event.GroupID) {
		h.shareShopping(event.GroupID, ShoppingTrip{UserID: userID})
	}
}

// endShoppingOfFormerMember ends the trip of someone whose membership the
// event ends: a former member does not show to the household as shopping.
func (h *Hub) endShoppingOfFormerMember(event Event) {
	if event.Type != "member:removed" && event.Type != "member:left" {
		return
	}
	if userID := formerMember(event); userID != "" {
		if h.shopping.end(event.GroupID, userID) {
			h.publishShopping(event.GroupID)
		}
		h.shareShopping(event.GroupID, ShoppingTrip{UserID: userID})
	}
}

// persistTimeout bounds how long a request waits for its events to be
// stored: its own work is done by then.
const persistTimeout = 5 * time.Second

// persist stores the events that are not transient, replacing each with its
// stored copy (id, version, origin, time). One that fails to store goes out
// here as it is, and is stored a little later for the other nodes.
func (h *Hub) persist(events []Event) {
	var durable []int
	for i := range events {
		// A household that is gone keeps no events; one with an id is stored
		// (Along).
		if !events[i].Transient && events[i].ID == "" && events[i].Type != "group:deleted" {
			durable = append(durable, i)
		}
	}
	if batch, ok := h.store.(BatchAppender); ok && len(durable) > 1 {
		pending := make([]Event, len(durable))
		for j, i := range durable {
			pending[j] = events[i]
		}
		ctx, cancel := context.WithTimeout(context.Background(), persistTimeout)
		stored, err := batch.AppendMany(ctx, pending)
		cancel()
		if err == nil {
			for j, i := range durable {
				events[i] = stored[j]
			}
			return
		}
		// One event that cannot be stored (its household just deleted) must
		// not take the others with it.
	}
	ctx, cancel := context.WithTimeout(context.Background(), persistTimeout)
	defer cancel()
	var failed []Event
	for _, i := range durable {
		stored, err := h.store.Append(ctx, events[i])
		if err == nil {
			events[i] = stored
		} else if storableLater(err) {
			failed = append(failed, events[i])
		}
	}
	h.storeLater(failed)
}

// storableLater reports whether an event may still be stored after err: not
// one of a household that is gone.
func storableLater(err error) bool {
	var pgErr *pgconn.PgError
	return !errors.As(err, &pgErr) || !strings.HasPrefix(pgErr.Code, "23") && !strings.HasPrefix(pgErr.Code, "22")
}

// storeLater keeps trying to store events the database could not take, so
// the apps on the other nodes hear of a change made in that moment too. This
// node's streams have them already.
func (h *Hub) storeLater(events []Event) {
	if len(events) == 0 {
		return
	}
	if h.storing.Add(1) > 256 {
		h.storing.Add(-1)
		return
	}
	safego.Go("store live events", func() {
		defer h.storing.Add(-1)
		for wait := time.Second; wait <= 32*time.Second && len(events) > 0; wait *= 2 {
			time.Sleep(wait)
			var left []Event
			for _, event := range events {
				ctx, cancel := context.WithTimeout(context.Background(), persistTimeout)
				_, err := h.store.Append(ctx, event)
				cancel()
				if err != nil && storableLater(err) {
					left = append(left, event)
				}
			}
			events = left
		}
	})
}

// firstTime reports whether id was not delivered here before, among the
// newest seenLimit ids.
func (h *Hub) firstTime(id string) bool {
	h.seenMu.Lock()
	defer h.seenMu.Unlock()
	if _, exists := h.seen[id]; exists {
		return false
	}
	h.seen[id] = struct{}{}
	if len(h.seenOrder) < seenLimit {
		h.seenOrder = append(h.seenOrder, id)
		return true
	}
	delete(h.seen, h.seenOrder[h.seenNext])
	h.seenOrder[h.seenNext] = id
	h.seenNext = (h.seenNext + 1) % seenLimit
	return true
}

// deliver fans an already persisted event to local subscribers. IDs are
// deduplicated because PostgreSQL NOTIFY also wakes the process that inserted
// a row; without this guard that process would deliver its own event twice.
func (h *Hub) deliver(event Event) {
	if event.ID != "" && !h.firstTime(event.ID) {
		return
	}
	h.mu.RLock()
	heard := len(h.clients[event.GroupID]) > 0
	h.mu.RUnlock()
	if !heard {
		return // nobody of this household has the app open here
	}
	frame, err := NewFrame(event)
	if err != nil {
		return
	}

	var behind []Listener
	h.mu.RLock()
	for l := range h.clients[event.GroupID] {
		if !l.Hear(frame) {
			behind = append(behind, l)
		}
	}
	h.mu.RUnlock()
	for _, l := range behind {
		h.Leave(event.GroupID, l)
	}
}

// OnlineUserIDs returns the distinct set of user IDs with at least one active
// connection to groupID, on this node or another one sharing presence through
// the store. Order is not guaranteed.
func (h *Hub) OnlineUserIDs(groupID string) []string {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return keys(h.onlineLocked(groupID))
}

func (h *Hub) localLocked(groupID string) map[string]struct{} {
	seen := make(map[string]struct{})
	for _, c := range h.clients[groupID] {
		if uid := c.userID; uid != "" && !c.unseen {
			seen[uid] = struct{}{}
		}
	}
	return seen
}

func (h *Hub) onlineLocked(groupID string) map[string]struct{} {
	seen := h.localLocked(groupID)
	for _, node := range h.nodes[groupID] {
		for _, uid := range node.userIDs {
			seen[uid] = struct{}{}
		}
	}
	return seen
}

func keys(set map[string]struct{}) []string {
	ids := make([]string, 0, len(set))
	for id := range set {
		ids = append(ids, id)
	}
	return ids
}

func (h *Hub) presenceChangedLocked(groupID string) {
	if h.presenceDirty == nil {
		return
	}
	h.presenceDirty[groupID] = struct{}{}
	select {
	case h.presenceKick <- struct{}{}:
	default:
	}
}

// sharePresence tells the other nodes who is online here: a group's users as
// soon as they change, and every group's again each presenceEvery, when it
// also forgets the nodes that stopped reporting.
func (h *Hub) sharePresence(ctx context.Context, sharer PresenceSharer) {
	ticker := time.NewTicker(h.presenceEvery)
	defer ticker.Stop()
	for {
		heartbeat := false
		select {
		case <-ctx.Done():
			return
		case <-h.presenceKick:
		case <-ticker.C:
			heartbeat = true
		}
		h.mu.Lock()
		groups := h.presenceDirty
		h.presenceDirty = make(map[string]struct{})
		if heartbeat {
			for groupID := range h.clients {
				groups[groupID] = struct{}{}
			}
		}
		reports := make(map[string][]string, len(groups))
		for groupID := range groups {
			reports[groupID] = keys(h.localLocked(groupID))
		}
		h.mu.Unlock()
		if len(reports) > 0 {
			shareCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			_ = sharer.SharePresence(shareCtx, reports)
			cancel()
		}
		if heartbeat {
			h.forgetSilentNodes()
		}
	}
}

// applyNodePresence records another node's online users for a group and
// shows the group's streams here the new roster when that changed it.
func (h *Hub) applyNodePresence(event Event) {
	var userIDs []string
	if err := json.Unmarshal(event.Payload, &userIDs); err != nil {
		return
	}
	h.mu.Lock()
	before := h.onlineLocked(event.GroupID)
	nodes := h.nodes[event.GroupID]
	if len(userIDs) == 0 {
		delete(nodes, event.Origin)
		if len(nodes) == 0 {
			delete(h.nodes, event.GroupID)
		}
	} else {
		if nodes == nil {
			nodes = make(map[string]nodePresence)
			h.nodes[event.GroupID] = nodes
		}
		nodes[event.Origin] = nodePresence{userIDs: userIDs, expires: time.Now().Add(3 * h.presenceEvery)}
	}
	changed := !maps.Equal(before, h.onlineLocked(event.GroupID))
	h.mu.Unlock()
	if changed {
		h.showPresence(event.GroupID)
	}
}

// forgetSilentNodes drops the users of nodes that stopped reporting, so a
// node that died leaves no one shown as here.
func (h *Hub) forgetSilentNodes() {
	now := time.Now()
	var changed []string
	h.mu.Lock()
	for groupID, nodes := range h.nodes {
		before := h.onlineLocked(groupID)
		maps.DeleteFunc(nodes, func(_ string, node nodePresence) bool { return now.After(node.expires) })
		if len(nodes) == 0 {
			delete(h.nodes, groupID)
		}
		if !maps.Equal(before, h.onlineLocked(groupID)) {
			changed = append(changed, groupID)
		}
	}
	h.mu.Unlock()
	for _, groupID := range changed {
		h.showPresence(groupID)
	}
}

// showPresence shows groupID's streams who is online: the whole set to the
// streams that take it, and who came or went since they were last shown to
// the ones that take deltas (nothing when no one did).
func (h *Hub) showPresence(groupID string) {
	h.mu.Lock()
	online := h.onlineLocked(groupID)
	shown := h.shown[groupID]
	var joined, left []string
	for id := range online {
		if _, ok := shown[id]; !ok {
			joined = append(joined, id)
		}
	}
	for id := range shown {
		if _, ok := online[id]; !ok {
			left = append(left, id)
		}
	}
	whole := false // whether any stream takes the whole set
	for _, c := range h.clients[groupID] {
		whole = whole || !c.presenceDelta
	}
	if len(h.clients[groupID]) > 0 {
		h.shown[groupID] = online
	}
	h.mu.Unlock()

	var state, delta *Frame
	if whole {
		state, _ = NewFrame(presenceState(groupID, keys(online)))
	}
	if len(joined) > 0 || len(left) > 0 {
		sort.Strings(joined)
		sort.Strings(left)
		payload, _ := json.Marshal(map[string][]string{"joined": nonNil(joined), "left": nonNil(left)})
		delta, _ = NewFrame(Event{Version: EventSchemaVersion, Type: PresenceDeltaType, GroupID: groupID, Payload: payload, Transient: true})
	}

	h.mu.RLock()
	defer h.mu.RUnlock()
	for l, c := range h.clients[groupID] {
		frame := state
		if c.presenceDelta {
			frame = delta
		}
		if frame != nil {
			l.Hear(frame) // the next one says it again
		}
	}
}

// presenceState is the "presence:state" event, whose payload is
// {"user_ids":[...]}.
func presenceState(groupID string, online []string) Event {
	sort.Strings(online)
	payload, _ := json.Marshal(map[string][]string{"user_ids": online})
	return Event{Version: EventSchemaVersion, Type: "presence:state", GroupID: groupID, Payload: payload, Transient: true}
}

func nonNil(ids []string) []string {
	if ids == nil {
		return []string{}
	}
	return ids
}

// PresenceFrame is who is online in groupID now, for a stream that has just
// opened, or takes the whole set again.
func (h *Hub) PresenceFrame(groupID string) (*Frame, error) {
	return NewFrame(presenceState(groupID, h.OnlineUserIDs(groupID)))
}

// BroadcastPresence tells groupID's streams who is online. Call it after a
// stream opened or closed, so everyone sees who is there.
func (h *Hub) BroadcastPresence(groupID string) { h.showPresence(groupID) }
