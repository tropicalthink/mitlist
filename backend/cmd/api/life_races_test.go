package main

import (
	"context"
	"fmt"
	"sync"
	"testing"

	"github.com/stretchr/testify/require"
)

// atOnce runs every fn at the same moment.
func atOnce(fns ...func()) {
	var wg sync.WaitGroup
	start := make(chan struct{})
	for _, fn := range fns {
		wg.Add(1)
		go func() { defer wg.Done(); <-start; fn() }()
	}
	close(start)
	wg.Wait()
}

// A lost guest is said to be a member while a housemate puts money on the
// guest: whichever lands first, no money stays under the merged name.
func TestMoneyOnAGuestBeingMerged(t *testing.T) {
	s := newAPIServer(t)
	for i := 0; i < runs("RACE_RUNS", 40); i++ {
		l := newLife(t, s, 3)
		ctx := context.Background()
		me, mate, guest := l.people[0], l.people[1], l.people[2]
		_, err := s.pool.Exec(ctx, "UPDATE users SET is_guest = true, guest_last_seen_at = now() - interval '3 hours' WHERE id = $1", guest.id)
		require.NoError(t, err)
		require.Less(t, l.send(me, "POST", "/groups/"+l.g+"/members/"+guest.id.String()+"/claim", "", nil).status, 300)
		two := []map[string]any{{"user_id": mate.id}, {"user_id": guest.id}}
		atOnce(
			func() { l.send(mate, "POST", "/groups/"+l.g+"/members/"+guest.id.String()+"/claim/confirm", "", nil) },
			func() {
				l.send(mate, "POST", "/expenses", "", map[string]any{"group_id": l.g, "payer_id": mate.id, "amount": 900, "currency": "EUR",
					"description": "xa", "date": "2026-12-01T00:00:00Z", "split_mode": "equal", "splits": two})
			},
			func() {
				l.send(mate, "POST", "/finance/settlements", "", map[string]any{"group_id": l.g, "from_user_id": mate.id, "to_user_id": guest.id, "amount": 100})
			},
			func() {
				l.send(mate, "POST", "/recurring-expenses", "", map[string]any{"group_id": l.g, "payer_id": guest.id, "amount": 900, "currency": "EUR",
					"description": "ra", "frequency": "monthly", "next_due": "2027-02-01T09:00:00Z", "is_active": true, "split_mode": "equal", "split_inputs": two})
			},
		)
		// The lost phone turns up and records a payment as the guest.
		l.send(guest, "POST", "/finance/settlements", "", map[string]any{"group_id": l.g, "from_user_id": me.id, "to_user_id": guest.id, "amount": 7})
		if problems := l.problems(); len(problems) > 0 {
			l.report(problems, int64(i))
		}
	}
}

// A chore only Ben does, and Ben moves out: the chore is the household's, not
// a chore nobody can finish.
func TestChoreOfSomeoneWhoLeftIsStillDoable(t *testing.T) {
	l := newLife(t, newAPIServer(t), 3)
	ann, ben := l.people[0], l.people[1]
	for _, frequency := range []string{"none", "weekly"} {
		id := idOf(t, l.send(ann, "POST", "/chores", "", map[string]any{"group_id": l.g, "name": "bins " + frequency, "frequency": frequency,
			"rotation_type": "rotate", "assignment_type": "round_robin", "assignment_config": []string{ben.id.String()}}), "chore")
		defer func() {
			if r := l.send(ann, "POST", "/chores/"+id+"/complete", "", map[string]any{}); r.status >= 300 {
				t.Errorf("%s: done answers %d %s", frequency, r.status, r.body)
			}
		}()
	}
	require.Less(t, l.send(ben, "DELETE", "/groups/"+l.g+"/members/"+ben.id.String(), "", nil).status, 300)
}

// Many shops split at the same moment, each on its own list: every one is
// recorded, none waits for a connection another one holds.
func TestManyListsSplitAtOnce(t *testing.T) {
	l := newLife(t, newAPIServer(t), 2)
	ann := l.people[0]
	var fns []func()
	for i := 0; i < 40; i++ {
		list := idOf(t, l.send(ann, "POST", "/lists", "", map[string]any{"group_id": l.g, "name": fmt.Sprint("shop ", i), "type": "shopping"}), "list")
		idOf(t, l.send(ann, "POST", "/lists/"+list+"/items", "", map[string]any{"name": "milk", "price_cents": 101}), "item")
		fns = append(fns, func() {
			if r := l.send(ann, "POST", "/lists/"+list+"/generate-expense", "", map[string]any{}); r.status != 201 {
				t.Errorf("%d %s", r.status, r.body)
			}
		})
	}
	atOnce(fns...)
}
