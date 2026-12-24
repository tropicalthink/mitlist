package handlers

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// Each API process relays the events the others write, a batch at a time, and
// hardly ever reads back its own: it delivered them when it published them (a
// list ops batch would otherwise cost one read per op after it answered). Only
// news of its own that outran the save's answer is read, together.
func TestSSEStore_ReadsEventsBackTogether(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "sse-own@example.com", "Password123!")
	now := time.Now().UTC()
	group := &models.Group{ID: uuid.New(), Name: "Flat", CreatedBy: user.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))

	start := func(name string) (*sse.Hub, *scaleTracer) {
		tr := &scaleTracer{}
		pool := newTracedPool(t, tr)
		t.Cleanup(pool.Close)
		hub := sse.New()
		hub.SetStore(sse.NewPostgresStore(pool, name))
		t.Cleanup(hub.Close)
		require.Eventually(t, func() bool { return listened(tr) }, 5*time.Second, 10*time.Millisecond)
		return hub, tr
	}
	writer, writerTrace := start("writer")
	relay, relayTrace := start("relay")
	events := relay.Subscribe(group.ID.String(), "")
	defer relay.Unsubscribe(group.ID.String(), events)
	writerTrace.take()
	relayTrace.take()

	batch := make([]sse.Event, 100)
	for i := range batch {
		batch[i] = sse.Event{Type: "list:item_created", GroupID: group.ID.String(), Payload: []byte("{}")}
	}
	writer.PublishMany(batch)
	for range batch {
		select {
		case <-events:
		case <-time.After(5 * time.Second):
			t.Fatal("the other process did not relay the event")
		}
	}
	time.Sleep(300 * time.Millisecond)
	assert.LessOrEqual(t, readsBack(relayTrace.take()), 10, "the other process reads a batch together")
	assert.LessOrEqual(t, readsBack(writerTrace.take()), 10, "the writer does not read its own events back one by one")
}

// A save of this process that takes long does not hold up the other
// processes' events. Before, the relay waited for its own saves on every event
// it heard of, fell behind on a busy machine, and an app that changed servers
// then never heard of what was still waiting.
func TestSSEStore_ASlowSaveHoldsNoOtherEventUp(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "sse-slow@example.com", "Password123!")
	now := time.Now().UTC()
	household := func(name string) string {
		group := &models.Group{ID: uuid.New(), Name: name, CreatedBy: user.ID, CreatedAt: now, UpdatedAt: now}
		require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
		return group.ID.String()
	}
	slow, quick := household("Slow"), household("Quick")
	tr := &scaleTracer{}
	pool := newTracedPool(t, tr)
	t.Cleanup(pool.Close)
	relay := sse.New()
	relay.SetStore(sse.NewPostgresStore(pool, "relay"))
	t.Cleanup(relay.Close)
	require.Eventually(t, func() bool { return listened(tr) }, 5*time.Second, 10*time.Millisecond)
	events := relay.Subscribe(quick, "")
	defer relay.Unsubscribe(quick, events)

	// The row the relay's own save refers to is held, so that save waits.
	tx, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	_, err = tx.Exec(ctx, "SELECT 1 FROM groups WHERE id = $1 FOR UPDATE", slow)
	require.NoError(t, err)
	saved := make(chan struct{})
	go func() {
		defer close(saved)
		relay.Publish(slow, sse.Event{Type: "list:item_created", Payload: []byte("{}")})
	}()
	time.Sleep(200 * time.Millisecond)

	other := sse.NewPostgresStore(testDB, "other")
	start := time.Now()
	for range 5 {
		_, err := other.Append(ctx, sse.Event{GroupID: quick, Type: "list:item_created", Payload: []byte("{}")})
		require.NoError(t, err)
	}
	for range 5 {
		select {
		case <-events:
		case <-time.After(5 * time.Second):
			t.Fatal("the other process's event never came")
		}
	}
	assert.Less(t, time.Since(start), 1500*time.Millisecond, "the relay waited for its own save")
	require.NoError(t, tx.Rollback(ctx))
	<-saved
}

func listened(tr *scaleTracer) bool {
	tr.mu.Lock()
	defer tr.mu.Unlock()
	for _, r := range tr.recs {
		if strings.HasPrefix(r.SQL, "LISTEN ") {
			return true
		}
	}
	return false
}

func readsBack(recs []stmtTrace) int {
	n := 0
	for _, r := range recs {
		if strings.Contains(r.SQL, "FROM sse_events WHERE id = ANY($1)") {
			n++
		}
	}
	return n
}
