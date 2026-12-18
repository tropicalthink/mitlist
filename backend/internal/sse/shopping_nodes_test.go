package sse

import (
	"context"
	"encoding/json"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// shoppersIn reads ch until a presence:shopping event comes, for up to wait.
func shoppersIn(ch chan []byte, wait time.Duration) ([]ShoppingPerson, bool) {
	deadline := time.After(wait)
	for {
		select {
		case data := <-ch:
			var event struct {
				Type    string `json:"type"`
				Payload struct {
					Shoppers []ShoppingPerson `json:"shoppers"`
				} `json:"payload"`
			}
			if json.Unmarshal(data, &event) == nil && event.Type == ShoppingEventType {
				return event.Payload.Shoppers, true
			}
		case <-deadline:
			return nil, false
		}
	}
}

// Sam opens a shopping trip through one API node while Alex's stream is on
// the other: Alex sees "Sam is shopping now", a stream that connects to that
// node mid-trip sees it too, the trip ends everywhere when Sam's "done" lands
// on either node, and it goes stale on the other node as it does on Sam's.
// Before, the trip lived on the node that took Sam's request only: production
// runs two nodes, so half the household never saw it.
func TestShoppingCrossesNodes(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, db := testDatabasePool(ctx, t, nil)
	groupID := uuid.NewString()
	nodeA, nodeB := New(), New()
	var clockB atomic.Int64
	clockB.Store(time.Now().UnixNano())
	nodeB.shopping.now = func() time.Time { return time.Unix(0, clockB.Load()) }
	nodeA.SetStore(NewPostgresStore(db, "shopping-node-a"))
	defer nodeA.Close()
	nodeB.SetStore(NewPostgresStore(db, "shopping-node-b"))
	defer nodeB.Close()

	alex := nodeB.Subscribe(groupID, "alex")
	// Node B may not be listening yet: Sam's app repeats itself on a trip
	// anyway, so say it until B's stream hears it.
	var heard []ShoppingPerson
	for i := 0; i < 50 && heard == nil; i++ {
		nodeA.SetShopping(groupID, "sam", []string{"groceries"})
		heard, _ = shoppersIn(alex, 100*time.Millisecond)
	}
	require.NotNil(t, heard, "a trip started on node A never reached a stream on node B")
	require.Len(t, heard, 1)
	require.Equal(t, "sam", heard[0].UserID)
	require.Equal(t, []string{"groceries"}, heard[0].ListIDs)
	// What a stream connecting to node B mid-trip is sent.
	require.Len(t, nodeB.Shoppers(groupID), 1, "node B's board does not know the trip")

	nodeB.EndShopping(groupID, "sam")
	require.Eventually(t, func() bool { return len(nodeA.Shoppers(groupID)) == 0 },
		5*time.Second, 20*time.Millisecond, "a trip ended through node B is still on node A")
	got, ok := shoppersIn(alex, time.Second)
	require.True(t, ok)
	require.Empty(t, got)

	// Expiry: node B forgets a trip from node A once it goes stale.
	sam := nodeA.Subscribe(groupID, "sam")
	nodeA.SetShopping(groupID, "sam", []string{"groceries"})
	_, _ = shoppersIn(sam, time.Second)
	got, ok = shoppersIn(alex, 5*time.Second)
	require.True(t, ok, "a renewed trip never reached node B")
	require.Len(t, got, 1)
	clockB.Add(int64(ShoppingStaleAfter + time.Second))
	require.Empty(t, nodeB.Shoppers(groupID), "node B kept a stale trip from node A")
}

// A household deleted through one node while someone shops in it is
// forgotten on every node, not only the one that took the delete.
func TestShoppingOfADeletedHouseholdGoesOnEveryNode(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, db := testDatabasePool(ctx, t, nil)
	groupID := uuid.NewString()
	nodeA, nodeB := New(), New()
	nodeA.SetStore(NewPostgresStore(db, "deleted-node-a"))
	defer nodeA.Close()
	nodeB.SetStore(NewPostgresStore(db, "deleted-node-b"))
	defer nodeB.Close()

	alex := nodeB.Subscribe(groupID, "alex")
	var heard []ShoppingPerson
	for i := 0; i < 50 && heard == nil; i++ {
		nodeA.SetShopping(groupID, "sam", []string{"groceries"})
		heard, _ = shoppersIn(alex, 100*time.Millisecond)
	}
	require.NotNil(t, heard, "the trip never reached node B")

	payload, _ := json.Marshal(map[string]string{"group_id": groupID})
	nodeA.Publish(groupID, Event{Type: "group:deleted", GroupID: groupID, Payload: payload})
	require.Empty(t, nodeA.Shoppers(groupID), "the node that deleted the household still holds its trip")
	require.Eventually(t, func() bool { return len(nodeB.Shoppers(groupID)) == 0 },
		5*time.Second, 20*time.Millisecond, "the other node still holds the deleted household's trip")
}
