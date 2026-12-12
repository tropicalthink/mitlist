package choreschedule

import (
	"fmt"
	"testing"
	"time"

	"github.com/google/uuid"
)

// The plans/064 measurement: a three-person flat where one person is away
// for two weeks, over 44 days. "Before" is the rotation without away mode:
// turns keep going to the person away, housemates cover one once it is three
// days overdue, and "whoever has done least" counts each chore's turns.
// "After" is away mode: turns due while someone is away pass on, and
// "whoever has done least" counts effort per day home across the household.

type simChore struct {
	name   string
	every  int
	effort int
	kind   string
	day    int // the first turn's day: weekly chores fall on different days, as the starter set spreads them
}

var simChores = []simChore{
	{"dishes", 1, 1, AssignRoundRobin, 0},
	{"bins", 7, 1, AssignRoundRobin, 0},
	{"bathroom", 7, 3, AssignLeastDone, 1},
	{"vacuum", 7, 2, AssignLeastDone, 2},
	{"kitchen", 7, 2, AssignRoundRobin, 3},
	{"mopping", 14, 2, AssignLeastDone, 4},
}

const (
	simDays      = 44
	simAwayFirst = 14 // days 14..27: two weeks away
	simAwayLast  = 27
	simCoverWait = 3
)

type simDone struct {
	day, effort int
	by          uuid.UUID
	chore       int
}

type simResult struct {
	overdue       int // turns done after their day
	overdueOnBack int // the away person's turns already late the day they are back
	backWeekShare float64
	balance       map[uuid.UUID]float64
	spread        float64 // points between the furthest ahead and furthest behind
}

func simulate(awayMode bool) simResult {
	members := []uuid.UUID{uuid.New(), uuid.New(), uuid.New()}
	traveller := members[0]
	isAway := func(id uuid.UUID, d int) bool {
		return id == traveller && d >= simAwayFirst && d <= simAwayLast
	}
	start := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	date := func(d int) time.Time { return start.AddDate(0, 0, d) }

	type turn struct {
		who uuid.UUID
		due int
	}
	current := make([]int, len(simChores))
	pending := make([]turn, len(simChores))
	ids := make([]uuid.UUID, len(simChores))
	for ci := range ids {
		ids[ci] = uuid.New()
	}
	var done []simDone

	// The household's ledger on day today; with knowsAway the traveller's
	// trip is in it (away mode), else nobody knows they were gone.
	ledger := func(today int, knowsAway bool) *Ledger {
		l := NewLedger(date(today))
		for _, m := range members {
			p := Presence{Joined: date(-60)}
			if knowsAway && m == traveller {
				p.Away = []DateRange{{Start: date(simAwayFirst), End: date(simAwayLast)}}
			}
			l.Members[m] = p
		}
		for _, d := range done {
			l.Add(d.by, date(d.day), d.effort)
		}
		for ci, p := range pending {
			l.Open = append(l.Open, OpenTurn{Chore: ids[ci], By: p.who, Due: date(p.due), Points: simChores[ci].effort})
		}
		return l
	}
	// The rotation before away mode: whoever is next, or for least-done the
	// fewest turns of this chore, ties from the current index.
	pickBefore := func(ci int) (uuid.UUID, int) {
		c := simChores[ci]
		cur := current[ci]
		if c.kind != AssignLeastDone {
			return members[cur%len(members)], (cur + 1) % len(members)
		}
		counts := map[uuid.UUID]int{}
		for _, d := range done {
			if d.chore == ci {
				counts[d.by]++
			}
		}
		best := cur % len(members)
		for i := 1; i < len(members); i++ {
			j := (cur + i) % len(members)
			if counts[members[j]] < counts[members[best]] {
				best = j
			}
		}
		return members[best], (best + 1) % len(members)
	}
	pick := func(ci, today, due int) uuid.UUID {
		if !awayMode {
			who, next := pickBefore(ci)
			current[ci] = next
			return who
		}
		away := map[uuid.UUID]bool{}
		for _, m := range members {
			if isAway(m, due) {
				away[m] = true
			}
		}
		who, next := PickAssignee(simChores[ci].kind, members, current[ci], ledger(today, true).SharesFor(ids[ci]), away)
		current[ci] = next
		return who
	}

	for ci, c := range simChores {
		current[ci] = ci % len(members)
		pending[ci] = turn{who: pick(ci, 0, c.day), due: c.day}
	}

	var r simResult
	for d := 0; d < simDays; d++ {
		if awayMode && d == simAwayFirst-1 {
			// The day before leaving they say so: turns due while away pass on.
			for ci := range simChores {
				p := pending[ci]
				if p.who == traveller && isAway(traveller, p.due) {
					pending[ci].who = pick(ci, d, p.due)
				}
			}
		}
		if d == simAwayLast+1 {
			for _, p := range pending {
				if p.who == traveller && p.due < d {
					r.overdueOnBack++
				}
			}
		}
		for ci, c := range simChores {
			p := pending[ci]
			if p.due > d {
				continue
			}
			doer := p.who
			if isAway(doer, d) {
				if d-p.due < simCoverWait {
					continue
				}
				for _, m := range members {
					if !isAway(m, d) {
						doer = m
						break
					}
				}
			}
			if d > p.due {
				r.overdue++
			}
			done = append(done, simDone{day: d, effort: c.effort, by: doer, chore: ci})
			next := p.due + c.every
			pending[ci] = turn{who: pick(ci, d, next), due: next}
		}
	}

	backTotal, backTraveller := 0, 0
	for _, d := range done {
		if d.day > simAwayLast && d.day <= simAwayLast+7 {
			backTotal += d.effort
			if d.by == traveller {
				backTraveller += d.effort
			}
		}
	}
	r.backWeekShare = float64(backTraveller) / float64(max(backTotal, 1))
	// Judge both runs by the same yardstick: each member's work against
	// their share of what was done while they were home.
	end := ledger(simDays-1, true)
	end.Open = nil
	final := end.Shares()
	r.balance = map[uuid.UUID]float64{}
	lo, hi := 1e9, -1e9
	for _, m := range members {
		v := final[m].Balance()
		r.balance[m] = v
		lo, hi = min(lo, v), max(hi, v)
	}
	r.spread = hi - lo
	return r
}

func describe(r simResult) string {
	return fmt.Sprintf("overdue turns %d, overdue on return %d, traveller's share of the week back %.0f%%, gap between furthest ahead and behind after the month %.1f points",
		r.overdue, r.overdueOnBack, r.backWeekShare*100, r.spread)
}

func TestAwayMode_TwoWeeksAwayInAThreePersonFlat(t *testing.T) {
	before := simulate(false)
	after := simulate(true)
	t.Logf("before: %s", describe(before))
	t.Logf("after:  %s", describe(after))

	if after.overdue != 0 || after.overdueOnBack != 0 {
		t.Errorf("with away mode, turns still went overdue: %s", describe(after))
	}
	if before.overdue == 0 {
		t.Errorf("the model without away mode never went overdue; it measures nothing")
	}
	if after.backWeekShare > 0.5 {
		t.Errorf("back home, the traveller took %.0f%% of the week's work: a pile-up", after.backWeekShare*100)
	}
	if after.spread > before.spread {
		t.Errorf("away mode left the month less fair: spread %.2f, was %.2f", after.spread, before.spread)
	}
}
