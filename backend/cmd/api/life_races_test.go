package main

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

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

// The last member deletes the household as someone joins it with its code:
// either they are in and it stands, or it is gone and they are told so.
func TestDeletingAHouseholdSomeoneIsJoining(t *testing.T) {
	l := newLife(t, newAPIServer(t), 2)
	ann, ben := l.people[0], l.people[1]
	for i := 0; i < runs("RACE_RUNS", 25); i++ {
		r := l.send(ann, "POST", "/groups", "", map[string]any{"name": "short lived", "currency": "EUR"})
		g := idOf(t, r, "group")
		code, _ := l.send(ann, "POST", "/groups/"+g+"/members", "", map[string]any{"role": "member"}).json()["code"].(string)
		var joined, deleted reply
		atOnce(func() { joined = l.send(ben, "POST", "/groups/join", "", map[string]any{"code": code}) },
			func() { deleted = l.send(ann, "DELETE", "/groups/"+g, "", nil) })
		stands := l.send(ann, "GET", "/groups/"+g, "", nil).status == 200
		if joined.status >= 500 || deleted.status >= 500 || (joined.status < 300) != stands || (deleted.status < 300) == stands {
			t.Fatalf("join %d %s\ndelete %d %s\nstands %v", joined.status, joined.body, deleted.status, deleted.body, stands)
		}
	}
}

// A person in a household of 50, in 20 households, with a list of 2,000
// lines and five years of bills: every screen's request still answers fast.
func TestABigHouseholdAnswers(t *testing.T) {
	if testing.Short() {
		t.Skip("slow")
	}
	l := newLife(t, newAPIServer(t), 2)
	ann := l.people[0]
	list := idOf(t, l.send(ann, "POST", "/lists", "", map[string]any{"group_id": l.g, "name": "all of it", "type": "shopping"}), "list")
	ctx := context.Background()
	exec := func(sql string, args ...any) {
		t.Helper()
		_, err := l.s.pool.Exec(ctx, sql, args...)
		require.NoError(t, err)
	}
	exec(`WITH u AS (INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified)
		SELECT gen_random_uuid(), 'big-' || i || '-' || $1::text || '@example.com', 'x', 'Person ' || i, '', true, true FROM generate_series(1, 48) i RETURNING id)
		INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) SELECT gen_random_uuid(), $1::uuid, id, 'member', now() FROM u`, l.g)
	exec(`WITH g AS (INSERT INTO groups (id, name, currency, created_by) SELECT gen_random_uuid(), 'Home ' || i, 'EUR', $1 FROM generate_series(1, 19) i RETURNING id)
		INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) SELECT gen_random_uuid(), id, $1, 'member', now() FROM g`, ann.id)
	exec(`INSERT INTO list_items (id, list_id, name, quantity, added_by, position, price_cents) SELECT gen_random_uuid(), $1, 'thing ' || i, 1, $2, i, 100 FROM generate_series(1, 2000) i`, list, ann.id)
	exec(`WITH e AS (INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date)
		SELECT gen_random_uuid(), $1, $2, 1000, 1000, 1, 'bill ' || i, 'other', 'EUR', '', now() - i * interval '6 hours' FROM generate_series(1, 7300) i RETURNING id)
		INSERT INTO splits (id, expense_id, user_id, amount, is_settled, group_id)
		SELECT gen_random_uuid(), e.id, m.user_id, 20, m.user_id = $2, $1 FROM e CROSS JOIN group_memberships m WHERE m.group_id = $1`, l.g, ann.id)
	exec(`ANALYZE`)
	for _, path := range []string{"/groups", "/groups/" + l.g + "/home?date=2026-12-23", "/groups/" + l.g + "/members", "/lists?group_id=" + l.g, "/lists/" + list + "/items",
		"/expenses?group_id=" + l.g, "/finance/summary?group_id=" + l.g, "/finance/settlements?group_id=" + l.g, "/activity?group_id=" + l.g, "/chores/current?group_id=" + l.g,
		"/calendar?group_id=" + l.g + "&from=2026-01-01&to=2026-12-31", "/finance/former-households", "/widget/snapshot"} {
		start := time.Now()
		r := l.send(ann, "GET", path, "", nil)
		took := time.Since(start)
		t.Logf("%4d %7d bytes %6s %s", r.status, len(r.body), took.Round(time.Millisecond), path)
		if r.status >= 500 || took > 2*time.Second {
			t.Errorf("GET %s: %d after %s", path, r.status, took)
		}
	}
	ids := make([]map[string]any, 0, 100)
	for i := 0; i < 100; i++ {
		ids = append(ids, map[string]any{"method": "POST", "path": "/lists/" + list + "/items", "idempotency_key": fmt.Sprint("big-", l.g, i), "body": map[string]any{"name": fmt.Sprint("more ", i)}})
	}
	for _, call := range []struct {
		method, path string
		body         any
	}{
		{"POST", "/lists/ops", map[string]any{"ops": ids}},
		{"POST", "/lists/" + list + "/generate-expense", map[string]any{}},
		{"POST", "/lists/" + list + "/items/clear", map[string]any{"only_checked": false}},
		{"POST", "/chores", map[string]any{"group_id": l.g, "name": "bins", "frequency": "weekly", "rotation_type": "rotate", "assignment_type": "round_robin"}},
		{"DELETE", "/groups/" + l.g + "/members/" + ann.id.String(), nil},
	} {
		start := time.Now()
		r := l.send(ann, call.method, call.path, "", call.body)
		took := time.Since(start)
		t.Logf("%4d %7d bytes %6s %s %s", r.status, len(r.body), took.Round(time.Millisecond), call.method, call.path)
		if r.status >= 400 || took > 5*time.Second {
			t.Errorf("%s %s: %d after %s: %s", call.method, call.path, r.status, took, trunc(r.body))
		}
	}
}
