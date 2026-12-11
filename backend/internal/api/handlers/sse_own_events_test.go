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

// Each API process relays the events the others write, but does not read
// back its own: it delivered them when it published them (a list ops batch
// would otherwise cost one read per op after it answered).
func TestSSEStore_ReadsBackOnlyOtherProcessesEvents(t *testing.T) {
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

	writer.PublishMany([]sse.Event{
		{Type: "list:item_created", GroupID: group.ID.String(), Payload: []byte("{}")},
		{Type: "list:item_updated", GroupID: group.ID.String(), Payload: []byte("{}")},
	})
	for i := 0; i < 2; i++ {
		select {
		case <-events:
		case <-time.After(5 * time.Second):
			t.Fatal("the other process did not relay the event")
		}
	}
	time.Sleep(300 * time.Millisecond)
	assert.Equal(t, 2, readsBack(relayTrace.take()), "the other process reads each event once")
	assert.Zero(t, readsBack(writerTrace.take()), "the writer reads none of its own events back")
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
		if strings.Contains(r.SQL, "FROM sse_events WHERE id = $1") {
			n++
		}
	}
	return n
}
