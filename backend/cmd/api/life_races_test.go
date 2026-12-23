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

// Amounts no household spends: whatever the server takes, the household's
// money can still be read, and still adds up.
func TestHugeAmountsNeverLockTheMoney(t *testing.T) {
	l := newLife(t, newAPIServer(t), 3)
	ann, ben, cem := l.people[0], l.people[1], l.people[2]
	post := func(amount any, currency string, rate float64, mode string, splits []map[string]any) reply {
		return l.send(ann, "POST", "/expenses", "", map[string]any{"group_id": l.g, "payer_id": ann.id, "amount": amount, "currency": currency,
			"fx_rate": rate, "description": "yacht", "date": "2026-12-01T12:00:00Z", "split_mode": mode, "splits": splits})
	}
	equal := []map[string]any{{"user_id": ann.id}, {"user_id": ben.id}, {"user_id": cem.id}}
	exact := func(a, b, c int64) []map[string]any {
		return []map[string]any{{"user_id": ann.id, "amount": a}, {"user_id": ben.id, "amount": b}, {"user_id": cem.id, "amount": c}}
	}
	const most = int64(9223372036854775807)
	replies := map[string]reply{
		"the most":       post(most, "EUR", 1, "equal", equal),
		"the most again": post(most-1, "EUR", 1, "equal", equal),
		"the limit":      post(10_000_000_000_000, "EUR", 1, "equal", equal),
		"sum wraps":      post(1000, "EUR", 1, "exact", exact(most, most, 1002)),
		"rate past it":   post(most, "JPY", 1000, "equal", equal),
		"rate to zero":   post(100, "JPY", 0.000001, "equal", equal),
	}
	for what, r := range replies {
		t.Logf("%s: %d %s", what, r.status, trunc(r.body))
		if r.status >= 500 {
			t.Errorf("%s: %d %s", what, r.status, r.body)
		}
	}
	r := l.send(ann, "POST", "/finance/settlements", "", map[string]any{"group_id": l.g, "from_user_id": ann.id, "to_user_id": ben.id, "amount": most})
	t.Logf("payment: %d %s", r.status, trunc(r.body))
	r = l.send(ann, "POST", "/recurring-expenses", "", map[string]any{"group_id": l.g, "payer_id": ann.id, "amount": most, "description": "rent", "currency": "EUR",
		"frequency": "monthly", "next_due": "2027-01-01T12:00:00Z", "is_active": true, "split_mode": "equal", "split_inputs": equal})
	t.Logf("repeating: %d %s", r.status, trunc(r.body))
	r = l.send(ann, "POST", "/lists", "", map[string]any{"group_id": l.g, "name": "yachts", "type": "shopping"})
	list := idOf(t, r, "list")
	for i := 0; i < 2; i++ {
		r = l.send(ann, "POST", "/lists/"+list+"/items", "", map[string]any{"name": fmt.Sprint("yacht ", i), "price_cents": most, "quantity": 1e300})
		t.Logf("item: %d %s", r.status, trunc(r.body))
	}
	for _, path := range []string{"/finance/summary?group_id=" + l.g, "/expenses?group_id=" + l.g, "/groups/" + l.g + "/home?date=2026-12-23", "/lists/" + list + "/items", "/lists/" + list, "/lists?group_id=" + l.g, "/activity?group_id=" + l.g, "/finance/settlements?group_id=" + l.g} {
		if r := l.send(ann, "GET", path, "", nil); r.status != 200 {
			t.Errorf("GET %s: %d %s", path, r.status, trunc(r.body))
		}
	}
	if r := l.send(ann, "POST", "/lists/"+list+"/generate-expense", "", map[string]any{}); r.status >= 500 {
		t.Errorf("split the shop: %d %s", r.status, r.body)
	}
	if problems := l.problems(); len(problems) > 0 {
		l.report(problems, 0)
	}
}
