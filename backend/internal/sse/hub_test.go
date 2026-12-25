package sse

import (
	"context"
	"encoding/json"
	"errors"
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type testEventStore struct {
	watch chan Event
	seen  []Event
}

func (s *testEventStore) Append(_ context.Context, event Event) (Event, error) {
	if event.ID == "" {
		event.ID = "1"
	}
	s.seen = append(s.seen, event)
	return event, nil
}

func (s *testEventStore) ListAfter(_ context.Context, _, _ string, _ int) ([]Event, error) {
	return append([]Event(nil), s.seen...), nil
}

func (s *testEventStore) Watch(_ context.Context) (<-chan Event, error) { return s.watch, nil }

// ── helpers ──────────────────────────────────────────────────────────────────

// recvBytes reads one encoded event from ch within timeout, failing the test on timeout.
func recvBytes(t *testing.T, ch chan []byte, timeout time.Duration) []byte {
	t.Helper()
	select {
	case data, ok := <-ch:
		require.True(t, ok, "channel closed unexpectedly")
		return data
	case <-time.After(timeout):
		t.Fatal("timed out waiting for event")
		return nil
	}
}

// recv reads and decodes one event from ch within timeout.
func recv(t *testing.T, ch chan []byte, timeout time.Duration) Event {
	t.Helper()
	data := recvBytes(t, ch, timeout)
	var evt Event
	require.NoError(t, json.Unmarshal(data, &evt))
	return evt
}

// sortedStringSlice converts a []string into a map-set for order-agnostic comparison.
func toSet(ss []string) map[string]struct{} {
	m := make(map[string]struct{}, len(ss))
	for _, s := range ss {
		m[s] = struct{}{}
	}
	return m
}

// ── Step 1: Basic publish / subscribe ────────────────────────────────────────

// TestPublishDelivers verifies that a Publish reaches a subscribed channel.
func TestPublishDelivers(t *testing.T) {
	h := New()
	ch := h.Subscribe("g", "u1")

	want := Event{Type: "x", GroupID: "g"}
	h.Publish("g", want)

	got := recv(t, ch, time.Second)
	assert.Equal(t, want.Type, got.Type)
	assert.Equal(t, want.GroupID, got.GroupID)
}

func TestDurablePublishUsesEnvelopeVersionAndDeduplicatesWatch(t *testing.T) {
	store := &testEventStore{watch: make(chan Event, 1)}
	h := New()
	h.SetStore(store)
	ch := h.Subscribe("g", "u1")

	h.Publish("g", Event{Type: "x", GroupID: "g"})
	got := recv(t, ch, time.Second)
	assert.Equal(t, EventSchemaVersion, got.Version)
	assert.Len(t, store.seen, 1)

	// PostgreSQL NOTIFY also reaches the writing process. The watcher must not
	// deliver this same durable ID twice.
	store.watch <- store.seen[0]
	select {
	case duplicate := <-ch:
		t.Fatalf("durable event delivered twice: %s", duplicate)
	case <-time.After(50 * time.Millisecond):
	}
}

func TestPublishDeliversSameEncodedBytesToSubscribers(t *testing.T) {
	h := New()
	ch1 := h.Subscribe("g", "u1")
	ch2 := h.Subscribe("g", "u2")

	want := Event{
		Type:    "pinwall:post_created",
		GroupID: "g",
		Payload: json.RawMessage(`{"id":"p1","text":"hello"}`),
	}
	h.Publish("g", want)

	data1 := recvBytes(t, ch1, time.Second)
	data2 := recvBytes(t, ch2, time.Second)
	require.Equal(t, data1, data2)

	var got Event
	require.NoError(t, json.Unmarshal(data1, &got))
	assert.Equal(t, want.Type, got.Type)
	assert.Equal(t, want.GroupID, got.GroupID)
	assert.JSONEq(t, string(want.Payload), string(got.Payload))
}

// TestPublishEmptyGroupNoPanic verifies that publishing to a group with no
// subscribers neither panics nor blocks.
func TestPublishEmptyGroupNoPanic(t *testing.T) {
	h := New()
	done := make(chan struct{})
	go func() {
		defer close(done)
		h.Publish("no-such-group", Event{Type: "x", GroupID: "no-such-group"})
	}()
	select {
	case <-done:
		// good
	case <-time.After(time.Second):
		t.Fatal("Publish to empty group blocked")
	}
}

// TestUnsubscribeClosesChannelAndCleansUp verifies that Unsubscribe:
//   - closes the channel (receive returns ok==false after drain)
//   - removes the group key from h.clients when the last subscriber leaves
func TestUnsubscribeClosesChannelAndCleansUp(t *testing.T) {
	h := New()
	ch := h.Subscribe("g", "u1")

	h.Unsubscribe("g", ch)

	// Drain any buffered events, then confirm closed.
	drained := false
	for {
		_, ok := <-ch
		if !ok {
			drained = true
			break
		}
	}
	assert.True(t, drained, "channel should be closed after Unsubscribe")

	// White-box: group key must be gone.
	h.mu.RLock()
	_, exists := h.clients["g"]
	h.mu.RUnlock()
	assert.False(t, exists, "group key should be removed when last subscriber leaves")
}

// ── Step 2: A stream that falls behind ───────────────────────────────────────

// A stream that stopped reading never holds a publish up, and is ended rather
// than skipped: its app reconnects and is replayed what it missed. Skipped,
// the next event moved its cursor past the lost ones for good.
func TestAStreamThatFallsBehindIsEnded(t *testing.T) {
	h := New()
	behind := h.Subscribe("g", "u1")
	reading := h.Subscribe("g", "u2")
	var got atomic.Int32
	go func() {
		for range reading {
			got.Add(1)
		}
	}()

	for range streamBuffer + 10 {
		h.Publish("g", Event{Type: "flood", GroupID: "g"})
		time.Sleep(20 * time.Microsecond)
	}

	count := 0
	for range behind { // ends because the channel was closed
		count++
	}
	assert.LessOrEqual(t, count, streamBuffer)
	require.Eventually(t, func() bool { return got.Load() >= streamBuffer+10 }, 2*time.Second, 5*time.Millisecond,
		"the stream that reads gets everything")
}

// The guard against delivering an event twice forgets the oldest id first;
// it forgot any at random, a fresh one included.
func TestTheNewestEventsAreRemembered(t *testing.T) {
	h := New()
	for i := range 3 * seenLimit {
		require.True(t, h.firstTime(strconv.Itoa(i)))
		require.False(t, h.firstTime(strconv.Itoa(max(0, i-seenLimit+1))))
	}
	assert.Len(t, h.seen, seenLimit)
}

// flakyStore cannot take a batch, nor (for a while) single events.
type flakyStore struct {
	testEventStore
	mu   sync.Mutex
	down bool
	kept []Event
}

func (s *flakyStore) AppendMany(context.Context, []Event) ([]Event, error) {
	return nil, errors.New("batch refused")
}

func (s *flakyStore) Append(_ context.Context, event Event) (Event, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.down {
		return event, errors.New("connection lost")
	}
	s.kept = append(s.kept, event)
	event.ID = strconv.Itoa(len(s.kept))
	return event, nil
}

// Changes made while the database cannot store their events still reach the
// other nodes, a moment later.
func TestEventsNotStoredAtOnceAreStoredLater(t *testing.T) {
	store := &flakyStore{down: true}
	h := New()
	h.store = store
	h.PublishMany([]Event{{Type: "list:item_created", GroupID: "g"}, {Type: "expense:created", GroupID: "g"}})
	store.mu.Lock()
	require.Empty(t, store.kept)
	store.down = false
	store.mu.Unlock()
	require.Eventually(t, func() bool {
		store.mu.Lock()
		defer store.mu.Unlock()
		return len(store.kept) == 2
	}, 5*time.Second, 20*time.Millisecond)
}

// ── Step 3: Presence derivation ───────────────────────────────────────────────

// TestOnlineUserIDsDedupAndExcludesAnonymous verifies that OnlineUserIDs:
//   - deduplicates multiple connections with the same userID
//   - excludes empty-string (anonymous) user IDs
func TestOnlineUserIDsDedupAndExcludesAnonymous(t *testing.T) {
	h := New()

	h.Subscribe("g", "u1") // connection 1
	h.Subscribe("g", "u1") // connection 2 — same user, different channel
	h.Subscribe("g", "u2")
	h.Subscribe("g", "") // anonymous

	ids := h.OnlineUserIDs("g")
	require.Len(t, ids, 2, "should deduplicate u1 and exclude anonymous")
	assert.Equal(t, toSet([]string{"u1", "u2"}), toSet(ids))
}

func TestTrySubscribeEnforcesUserAndIPLimitsAndCleanup(t *testing.T) {
	h := NewWithLimits(2, 2)
	user := "u1"
	ip := "192.0.2.10"

	ch1, ok := h.TrySubscribe("g1", user, ip)
	require.True(t, ok)
	ch2, ok := h.TrySubscribe("g2", user, ip)
	require.True(t, ok)
	if _, ok := h.TrySubscribe("g3", user, "192.0.2.11"); ok {
		t.Fatal("third connection for a user should be rejected")
	}
	if _, ok := h.TrySubscribe("g3", "u2", ip); ok {
		t.Fatal("third connection for an IP should be rejected")
	}

	// Cleanup must release both counters, and a repeated cleanup must be safe.
	h.Unsubscribe("g1", ch1)
	h.Unsubscribe("g1", ch1)
	ch3, ok := h.TrySubscribe("g3", user, ip)
	require.True(t, ok)
	h.Unsubscribe("g2", ch2)
	h.Unsubscribe("g3", ch3)
}

// TestBroadcastPresenceShape verifies that BroadcastPresence emits an event
// with Type=="presence:state" and a Payload decodable as {"user_ids":[...]}.
func TestBroadcastPresenceShape(t *testing.T) {
	h := New()
	ch := h.Subscribe("g", "u1")

	h.BroadcastPresence("g")

	evt := recv(t, ch, time.Second)
	assert.Equal(t, "presence:state", evt.Type)
	assert.Equal(t, "g", evt.GroupID)

	var pld struct {
		UserIDs []string `json:"user_ids"`
	}
	err := json.Unmarshal(evt.Payload, &pld)
	require.NoError(t, err, "Payload must be valid JSON with user_ids field")
	assert.Equal(t, toSet([]string{"u1"}), toSet(pld.UserIDs))
}

// TestUnsubscribeUpdatesPresence verifies that after one of two same-group
// users unsubscribes, OnlineUserIDs drops that user (when they had only one
// connection).
func TestUnsubscribeUpdatesPresence(t *testing.T) {
	h := New()
	ch1 := h.Subscribe("g", "u1")
	h.Subscribe("g", "u2")

	// Confirm both are online.
	ids := h.OnlineUserIDs("g")
	require.Equal(t, toSet([]string{"u1", "u2"}), toSet(ids))

	// u1 disconnects.
	h.Unsubscribe("g", ch1)

	ids = h.OnlineUserIDs("g")
	assert.Equal(t, toSet([]string{"u2"}), toSet(ids), "u1 should be gone after unsubscribe")
}

// ── Step 3b: the whole presence set ──────────────────────────────────────────

// TestPresenceFrame verifies that PresenceFrame is an event with
// Type=="presence:state" and a Payload whose user_ids match OnlineUserIDs for
// the same group (order-agnostic).
func TestPresenceFrame(t *testing.T) {
	h := New()
	h.Subscribe("g", "u1")
	h.Subscribe("g", "u2")
	h.Subscribe("g", "u2") // duplicate — should be deduplicated
	h.Subscribe("g", "")   // anonymous — should be excluded

	frame, err := h.PresenceFrame("g")
	require.NoError(t, err)
	var ev Event
	require.NoError(t, json.Unmarshal(frame.JSON, &ev))
	assert.Equal(t, "data: "+string(frame.JSON)+"\n\n", string(frame.Wire))

	assert.Equal(t, "presence:state", ev.Type)
	assert.Equal(t, "g", ev.GroupID)

	var pld struct {
		UserIDs []string `json:"user_ids"`
	}
	require.NoError(t, json.Unmarshal(ev.Payload, &pld))

	wantIDs := h.OnlineUserIDs("g")
	assert.Equal(t, toSet(wantIDs), toSet(pld.UserIDs),
		"PresenceFrame user_ids must match OnlineUserIDs for the same group")
}

// ── Step 4: Concurrency / race test ──────────────────────────────────────────

// TestConcurrencyRace stresses subscribe/publish/unsubscribe concurrently to
// surface data races and "send on closed channel" panics.
// Run with: go test -race ./internal/sse/...
func TestConcurrencyRace(t *testing.T) {
	h := New()

	const (
		subWorkers = 20
		iterations = 200
		pubWorkers = 4
		deadline   = 10 * time.Second
	)

	ctx := make(chan struct{})
	go func() {
		time.Sleep(deadline)
		close(ctx)
	}()

	var wg sync.WaitGroup

	// Subscriber goroutines: each repeatedly subscribes, drains a few, unsubscribes.
	for i := 0; i < subWorkers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for j := 0; j < iterations; j++ {
				select {
				case <-ctx:
					return
				default:
				}
				ch := h.Subscribe("g", "user")
				// Drain up to a few events (non-blocking).
				for k := 0; k < 3; k++ {
					select {
					case <-ch:
					default:
					}
				}
				h.Unsubscribe("g", ch)
			}
		}()
	}

	// Publisher goroutines: hammer Publish and BroadcastPresence.
	for i := 0; i < pubWorkers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for j := 0; j < iterations*subWorkers/pubWorkers; j++ {
				select {
				case <-ctx:
					return
				default:
				}
				h.Publish("g", Event{Type: "stress", GroupID: "g"})
				if j%10 == 0 {
					h.BroadcastPresence("g")
				}
			}
		}()
	}

	done := make(chan struct{})
	go func() {
		wg.Wait()
		close(done)
	}()

	select {
	case <-done:
		// Completed within deadline — good.
	case <-ctx:
		t.Fatal("concurrency test exceeded deadline")
	}
}

func TestHubOnPublishSeesLocalEventsOnce(t *testing.T) {
	h := New()
	var seen []Event
	h.OnPublish(func(e Event) { seen = append(seen, e) })
	h.Publish("group-1", Event{Type: "list:item_created"})
	h.deliver(Event{ID: "relayed-1", Type: "list:item_updated", GroupID: "group-1"})
	if len(seen) != 1 || seen[0].Type != "list:item_created" || seen[0].GroupID != "group-1" {
		t.Fatalf("observer saw %+v, want only the local publish", seen)
	}
}

// TestPresenceDeltaStreamsGetWhoCameOrWent: a stream that asked for deltas
// gets who came or went, nothing when no one did; a stream that did not
// still gets the whole set every time.
func TestPresenceDeltaStreamsGetWhoCameOrWent(t *testing.T) {
	h := New()
	whole := h.Subscribe("g", "u1")
	delta := h.SubscribeWith("g", "u2", SubscribeOptions{PresenceDelta: true})
	h.BroadcastPresence("g")
	drainAll(whole)
	drainAll(delta)

	u3 := h.Subscribe("g", "u3")
	h.BroadcastPresence("g")
	evt := recv(t, whole, time.Second)
	assert.Equal(t, "presence:state", evt.Type)
	var state struct {
		UserIDs []string `json:"user_ids"`
	}
	require.NoError(t, json.Unmarshal(evt.Payload, &state))
	assert.Equal(t, toSet([]string{"u1", "u2", "u3"}), toSet(state.UserIDs))

	evt = recv(t, delta, time.Second)
	assert.Equal(t, PresenceDeltaType, evt.Type)
	var change struct {
		Joined []string `json:"joined"`
		Left   []string `json:"left"`
	}
	require.NoError(t, json.Unmarshal(evt.Payload, &change))
	assert.Equal(t, []string{"u3"}, change.Joined)
	assert.Empty(t, change.Left)

	// A second tab of someone already here changes nothing.
	h.Subscribe("g", "u3")
	h.BroadcastPresence("g")
	recv(t, whole, time.Second)
	select {
	case frame := <-delta:
		t.Fatalf("no one came or went, got %s", frame)
	case <-time.After(50 * time.Millisecond):
	}

	h.Unsubscribe("g", u3)
	h.BroadcastPresence("g")
	recv(t, whole, time.Second)
	select {
	case frame := <-delta:
		t.Fatalf("u3 still has a tab open, got %s", frame)
	case <-time.After(50 * time.Millisecond):
	}
}

func drainAll(ch chan []byte) {
	for {
		select {
		case <-ch:
		default:
			return
		}
	}
}
