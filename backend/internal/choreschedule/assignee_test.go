package choreschedule

import (
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestPickAssignee(t *testing.T) {
	a, b, c := uuid.New(), uuid.New(), uuid.New()
	order := []uuid.UUID{a, b, c}
	month := func(points ...int) map[uuid.UUID]Share {
		return map[uuid.UUID]Share{a: {Points: points[0], Owed: 4}, b: {Points: points[1], Owed: 4}, c: {Points: points[2], Owed: 4}}
	}

	t.Run("round robin takes the member up next", func(t *testing.T) {
		got, next := PickAssignee(AssignRoundRobin, order, 2, nil, nil)
		if got != c || next != 0 {
			t.Fatalf("got %v next %d", got, next)
		}
	})

	t.Run("round robin passes over someone away, who misses that turn", func(t *testing.T) {
		got, next := PickAssignee(AssignRoundRobin, order, 1, nil, map[uuid.UUID]bool{b: true})
		if got != c || next != 0 {
			t.Fatalf("got %v next %d, want c and 0", got, next)
		}
	})

	t.Run("everyone away still gives the turn to someone", func(t *testing.T) {
		got, _ := PickAssignee(AssignRoundRobin, order, 1, nil, map[uuid.UUID]bool{a: true, b: true, c: true})
		if got != b {
			t.Fatalf("got %v, want b", got)
		}
	})

	t.Run("least done takes whoever did the fewest points", func(t *testing.T) {
		got, next := PickAssignee(AssignLeastDone, order, 0, month(6, 2, 4), nil)
		if got != b || next != 2 {
			t.Fatalf("got %v next %d, want b and 2", got, next)
		}
	})

	t.Run("least done weighs what each owed", func(t *testing.T) {
		// a did least, but was away most of the month and owed little.
		shares := map[uuid.UUID]Share{a: {Points: 3, Owed: 2}, b: {Points: 6, Owed: 8}, c: {Points: 9, Owed: 8}}
		got, _ := PickAssignee(AssignLeastDone, order, 0, shares, nil)
		if got != b {
			t.Fatalf("got %v, want b", got)
		}
	})

	t.Run("least done passes over someone away", func(t *testing.T) {
		got, _ := PickAssignee(AssignLeastDone, order, 0, month(6, 2, 4), map[uuid.UUID]bool{b: true})
		if got != c {
			t.Fatalf("got %v, want c", got)
		}
	})

	t.Run("least done breaks a tie from the member up next", func(t *testing.T) {
		// A new household has done nothing: its least-done chores go round
		// instead of all landing on the first member.
		got, _ := PickAssignee(AssignLeastDone, order, 2, month(1, 0, 0), nil)
		if got != c {
			t.Fatalf("got %v, want c", got)
		}
		got, _ = PickAssignee(AssignLeastDone, order, 0, month(0, 0, 0), nil)
		if got != a {
			t.Fatalf("got %v, want a", got)
		}
	})

	t.Run("random can pick anyone home and keeps the index", func(t *testing.T) {
		defer func(orig func(int) int) { RandIntN = orig }(RandIntN)
		RandIntN = func(n int) int { return n - 1 }
		got, next := PickAssignee(AssignRandom, order, 0, nil, nil)
		if got != c || next != 0 {
			t.Fatalf("got %v next %d, want c and 0", got, next)
		}
		got, _ = PickAssignee(AssignRandom, order, 0, nil, map[uuid.UUID]bool{c: true})
		if got != b {
			t.Fatalf("got %v, want b (c is away)", got)
		}
	})
}

func TestLedgerShares(t *testing.T) {
	d := func(day int) time.Time { return time.Date(2026, 12, day, 0, 0, 0, 0, time.UTC) }
	a, b, c := uuid.New(), uuid.New(), uuid.New()
	ledger := NewLedger(d(30))
	ledger.Members[a] = Presence{Joined: d(1), Away: []DateRange{{d(8), d(21)}}}
	ledger.Members[b] = Presence{Joined: d(1)}
	ledger.Members[c] = Presence{Joined: d(25)}
	ledger.Add(a, d(2), 3)                   // a and b home: 1.5 each
	ledger.Add(b, d(10), 4)                  // a away, c not here yet: b owes it all
	ledger.Add(c, d(26), 6)                  // all home: 2 each
	ledger.Add(uuid.New(), d(26), 9)         // someone who has left: not counted
	ledger.Add(b, d(1).AddDate(0, 0, -5), 9) // before the window

	shares := ledger.Shares()
	want := map[uuid.UUID]Share{
		a: {Points: 3, Owed: 1.5 + 2},
		b: {Points: 4, Owed: 1.5 + 4 + 2},
		c: {Points: 6, Owed: 2},
	}
	for id, w := range want {
		if got := shares[id]; got.Points != w.Points || got.Owed < w.Owed-1e-9 || got.Owed > w.Owed+1e-9 {
			t.Fatalf("%v: got %+v, want %+v", id, got, w)
		}
	}
	if away := ledger.AwayOn(d(15)); !away[a] || away[b] || away[c] {
		t.Fatalf("away on the 15th: %v", away)
	}
	if !ledger.Home(a, d(22)) || ledger.Home(c, d(24)) {
		t.Fatal("home: a is back on the 22nd, c joined on the 25th")
	}
}
