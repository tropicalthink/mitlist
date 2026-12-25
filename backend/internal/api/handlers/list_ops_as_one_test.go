package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/sse"
)

func patchItemOp(listID uuid.UUID, key, itemID string, body map[string]any) map[string]any {
	return map[string]any{
		"method": http.MethodPatch, "path": "/lists/" + listID.String() + "/items/" + itemID,
		"idempotency_key": key, "body": body,
	}
}

func countRows(t *testing.T, query string, args ...any) (n int) {
	t.Helper()
	require.NoError(t, testDB.QueryRow(context.Background(), query, args...).Scan(&n))
	return n
}

// A full batch keeps the order things were written down in, and each op's
// answer is there for whoever sends it again.
func TestListOps_AFullBatchKeepsItsOrderAndIsSavedOnce(t *testing.T) {
	f := newListOpsFixture(t, "ops-full@example.com")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	var ops []map[string]any
	var names []string
	for i := range maxListOpsPerBatch {
		names = append(names, fmt.Sprintf("Thing %02d", i))
		ops = append(ops, createItemOp(f.listID, fmt.Sprintf("createItem:%d", i), names[i]))
	}
	first := sendListOps(t, router, f.token, ops, nil)
	require.Len(t, first, len(ops))
	for i, r := range first {
		require.Equal(t, http.StatusCreated, r.Status, i)
	}
	require.Equal(t, names, listItemNames(t, f.listID))
	require.Equal(t, len(ops), countRows(t, "SELECT count(*) FROM request_idempotency WHERE state = 'completed' AND response_status = 201"))

	// The answer was lost: the same batch again, and one of them alone.
	require.Equal(t, first, sendListOps(t, router, f.token, ops, nil))
	alone := sendListOps(t, router, f.token, ops[41:42], nil)
	require.Equal(t, first[41], alone[0])
	require.Equal(t, names, listItemNames(t, f.listID))
}

// Two servers get the same batch at the same moment: a phone gave up on one
// and asked the other.
func TestListOps_TheSameBatchOnTwoServersAtOnce(t *testing.T) {
	f := newListOpsFixture(t, "ops-twice@example.com")
	servers := []http.Handler{newListOpsRouter(t, newTestGroupRepo(), nil), newListOpsRouter(t, newTestGroupRepo(), nil)}
	for round := range 5 {
		var ops []map[string]any
		for i := range 30 {
			ops = append(ops, createItemOp(f.listID, fmt.Sprintf("createItem:%d-%d", round, i), fmt.Sprintf("Thing %d-%d", round, i)))
		}
		answers := make([][]sentListOpResult, len(servers))
		var wg sync.WaitGroup
		for i, server := range servers {
			wg.Go(func() { answers[i] = sendListOps(t, server, f.token, ops, nil) })
		}
		wg.Wait()
		// Whoever stopped at one the other was still saving asks again.
		for i, server := range servers {
			for range 20 {
				if len(answers[i]) == len(ops) && answers[i][len(ops)-1].RetryAfter == "" {
					break
				}
				time.Sleep(50 * time.Millisecond)
				answers[i] = sendListOps(t, server, f.token, ops, nil)
			}
		}
		require.Len(t, answers[0], len(ops))
		for i := range ops {
			require.Equal(t, http.StatusCreated, answers[0][i].Status)
			require.Equal(t, itemIDOf(t, answers[0][i]), itemIDOf(t, answers[1][i]))
		}
		require.Equal(t, (round+1)*len(ops), countRows(t, "SELECT count(*) FROM list_items WHERE list_id = $1", f.listID))
	}
}

// Ops that need each other are not run side by side, and one that fails
// takes nobody with it.
func TestListOps_EachOpSeesWhatTheOnesBeforeItDid(t *testing.T) {
	f := newListOpsFixture(t, "ops-chain@example.com")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	made := sendListOps(t, router, f.token, []map[string]any{
		createItemOp(f.listID, "createItem:a", "Milk"), createItemOp(f.listID, "createItem:b", "Eggs"),
	}, nil)
	milk, eggs := itemIDOf(t, made[0]), itemIDOf(t, made[1])

	results := sendListOps(t, router, f.token, []map[string]any{
		patchItemOp(f.listID, "updateItem:1", milk, map[string]any{"checked": true}),
		patchItemOp(f.listID, "updateItem:2", eggs, map[string]any{"name": "Free range eggs"}),
		patchItemOp(f.listID, "updateItem:3", uuid.NewString(), map[string]any{"checked": true}),
		patchItemOp(f.listID, "updateItem:4", eggs, map[string]any{"quantity": -3}),
		patchItemOp(f.listID, "updateItem:5", milk, map[string]any{"checked": false}),
		patchItemOp(f.listID, "updateItem:6", milk, map[string]any{"note": "the blue one"}),
		{"method": http.MethodDelete, "path": "/lists/" + f.listID.String() + "/items/" + eggs, "idempotency_key": "deleteItem:7"},
		createItemOp(f.listID, "createItem:8", "Tea"),
	}, nil)
	require.Len(t, results, 8)
	for i, want := range []int{200, 200, 404, 400, 200, 200, 204, 201} {
		assert.Equal(t, want, results[i].Status, i)
	}
	var last struct {
		Checked bool   `json:"checked"`
		Note    string `json:"note"`
	}
	require.NoError(t, json.Unmarshal(results[5].Body, &last))
	assert.False(t, last.Checked)
	assert.Equal(t, "the blue one", last.Note)
	assert.Equal(t, []string{"Milk", "Tea"}, listItemNames(t, f.listID))
	assert.Equal(t, 0, countRows(t, "SELECT count(*) FROM request_idempotency WHERE state = 'completed' AND response_status >= 400"))
}

// Two people change the same things in opposite order, which Postgres ends
// for one of them.
func TestListOps_TwoBatchesInEachOthersWay(t *testing.T) {
	f := newListOpsFixture(t, "ops-cross@example.com")
	hub := sse.New()
	hub.SetStore(storeOnly{sse.NewPostgresStore(testDB)})
	router := newListOpsRouter(t, newTestGroupRepo(), hub)
	var creates []map[string]any
	for i := range 40 {
		creates = append(creates, createItemOp(f.listID, fmt.Sprintf("createItem:%d", i), fmt.Sprintf("Thing %d", i)))
	}
	created := sendListOps(t, router, f.token, creates, nil)
	const rounds = 5
	for round := range rounds {
		var wg sync.WaitGroup
		for side := range 2 {
			wg.Go(func() {
				var ops []map[string]any
				for i := range created {
					if side == 1 {
						i = len(created) - 1 - i
					}
					ops = append(ops, patchItemOp(f.listID, fmt.Sprintf("updateItem:%d-%d-%d", round, side, i), itemIDOf(t, created[i]),
						map[string]any{"quantity": round*2 + side + 2}))
				}
				for i, r := range sendListOps(t, router, f.token, ops, nil) {
					assert.Equal(t, http.StatusOK, r.Status, "%d: %s", i, r.Body)
				}
			})
		}
		wg.Wait()
	}
	hub.Flush(5 * time.Second)
	assert.Equal(t, len(created)*2*rounds, countRows(t, "SELECT count(*) FROM sse_events WHERE group_id = $1 AND event_type = 'list:item_updated'", f.group.ID),
		"each change is told once, whichever way it was saved")
}
