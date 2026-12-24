package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// storeOnly is a PostgresStore without its LISTEN relay, so a test sees only
// what a request writes.
type storeOnly struct{ s *sse.PostgresStore }

func (o storeOnly) Append(ctx context.Context, e sse.Event) (sse.Event, error) {
	return o.s.Append(ctx, e)
}

func (o storeOnly) AppendMany(ctx context.Context, events []sse.Event) ([]sse.Event, error) {
	return o.s.AppendMany(ctx, events)
}

func (o storeOnly) ListAfter(ctx context.Context, groupID, afterID string, limit int) ([]sse.Event, error) {
	return o.s.ListAfter(ctx, groupID, afterID, limit)
}

// tickOps ticks each created item.
func tickOps(t *testing.T, f listOpsFixture, created []sentListOpResult) []map[string]any {
	var ops []map[string]any
	for i, r := range created {
		ops = append(ops, map[string]any{
			"method": http.MethodPatch, "path": "/lists/" + f.listID.String() + "/items/" + itemIDOf(t, r),
			"idempotency_key": fmt.Sprintf("updateItem:%d", i), "body": map[string]any{"checked": true},
		})
	}
	return ops
}

// A batch stores one event per op, in op order, each naming the app that sent
// it.
func TestListOps_StoresEveryEventInOpOrder(t *testing.T) {
	f := newListOpsFixture(t, "ops-stored@example.com")
	hub := sse.New()
	hub.SetStore(storeOnly{sse.NewPostgresStore(testDB)})
	router := newListOpsRouter(t, newTestGroupRepo(), hub)
	client := map[string]string{"X-Mitlist-Client-Id": "5b1d-install-01"}

	var creates []map[string]any
	for i := 0; i < 5; i++ {
		creates = append(creates, createItemOp(f.listID, fmt.Sprintf("createItem:%d", i), fmt.Sprintf("Item %d", i)))
	}
	created := sendListOps(t, router, f.token, creates, client)
	ticked := sendListOps(t, router, f.token, tickOps(t, f, created[:3]), client)
	require.Len(t, ticked, 3)

	var want []string
	for _, r := range created {
		want = append(want, "list:item_created "+itemIDOf(t, r))
	}
	for _, r := range created[:3] {
		want = append(want, "list:item_updated "+itemIDOf(t, r))
	}
	rows, err := testDB.Query(context.Background(),
		"SELECT event_type, payload->>'item_id', payload->>'client_id' FROM sse_events WHERE group_id = $1 ORDER BY id", f.group.ID)
	require.NoError(t, err)
	var got []string
	for rows.Next() {
		var eventType, itemID, clientID string
		require.NoError(t, rows.Scan(&eventType, &itemID, &clientID))
		assert.Equal(t, "5b1d-install-01", clientID)
		got = append(got, eventType+" "+itemID)
	}
	require.NoError(t, rows.Err())
	assert.Equal(t, want, got)
}

// A batch of list writes costs each op its write and its idempotency record
// (claimed, then completed); the list, the membership and the events are
// read or written once per batch. Each write is a commit, and commits are
// what a batch's time goes to (plans/064).
func TestListOps_StatementBudget(t *testing.T) {
	f := newListOpsFixture(t, "ops-budget@example.com")
	tr := &scaleTracer{}
	pool := newTracedPool(t, tr)
	t.Cleanup(pool.Close)
	hub := sse.New()
	hub.SetStore(storeOnly{sse.NewPostgresStore(pool)})
	svc := services.NewListService(repositories.NewListRepository(pool), repositories.NewGroupRepository(pool))
	svc.SetHub(hub)
	h := NewListHandler(svc, nil)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", func(r chi.Router) {
		r.Use(middleware.Idempotency(trip.New(pool)))
		h.RegisterRoutes(r)
		NewListOpsHandler(h, "/api/v1", middleware.Idempotency(trip.New(pool))).RegisterRoutes(r)
	})

	const n = 20
	var creates []map[string]any
	for i := 0; i < n; i++ {
		creates = append(creates, createItemOp(f.listID, fmt.Sprintf("createItem:%d", i), fmt.Sprintf("Item %d", i)))
	}
	tr.take()
	created := sendListOps(t, r, f.token, creates, nil)
	createStatements := len(tr.take())
	ticked := sendListOps(t, r, f.token, tickOps(t, f, created), nil)
	tickStatements := len(tr.take())
	for _, res := range append(created, ticked...) {
		require.Less(t, res.Status, 300)
	}
	t.Logf("statements: %d creates %d, %d ticks %d", n, createStatements, n, tickStatements)
	// Per create: claim, insert, complete. Per tick: claim, read, update,
	// complete. Per batch: the list, the membership, the events.
	assert.LessOrEqual(t, createStatements, 3*n+3)
	assert.LessOrEqual(t, tickStatements, 4*n+3)
}
