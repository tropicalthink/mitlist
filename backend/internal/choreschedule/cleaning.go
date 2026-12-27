package choreschedule

import (
	"slices"
	"time"

	"github.com/google/uuid"
)

// A household's cleaning plan (plans/076): everyone has an area for the week,
// then all swap. What is here says who has which area when. The app works out
// the same (utils/cleaning_plan.dart); contracts/cleaning/weeks_v1.json holds
// the two to each other.

// Holders says who has each of areas areas in week number week, of people in
// their order. Everybody moves one area on each week.
//
// With fewer areas than people some have the week off, as far apart as the
// numbers allow; with share nobody has: whoever would, joins somebody, and
// after each time round somebody else. With more areas than people each has
// some. Over one time round (as many weeks as there are people, or with share
// areas) everyone has had every area equally often.
func Holders(people []uuid.UUID, areas, week int, share bool) [][]uuid.UUID {
	n, m := len(people), areas
	out := make([][]uuid.UUID, m)
	if n == 0 || m == 0 {
		return out
	}
	if share && m < n {
		// After each time round somebody else is company. Where everybody
		// always has as much of it as the others, each row of m people moves
		// on by its number; else all change places, so that who is alone on an
		// area goes round too (by two with two areas, or all would have the
		// same one twice running).
		round, on, row := floorDiv(week, m), 1, 0
		if m == 2 {
			on = 2
		}
		if n%m == 0 {
			on, row = 0, 1
		}
		for j, id := range people {
			at := mod(j+on*round, n)
			i := mod(at+week+row*round*(at/m), m)
			out[i] = append(out[i], id)
		}
		return out
	}
	for i := range out {
		at := i
		if m < n {
			at = i * n / m
		}
		out[i] = []uuid.UUID{people[mod(at-week, n)]}
	}
	return out
}

// Swap is two people who change places for one week.
type Swap struct{ A, B uuid.UUID }

// Swapped is holders after swaps, in their order.
func Swapped(holders [][]uuid.UUID, swaps []Swap) [][]uuid.UUID {
	out := make([][]uuid.UUID, len(holders))
	for i, held := range holders {
		out[i] = slices.Clone(held)
		for _, s := range swaps {
			for j, id := range out[i] {
				switch id {
				case s.A:
					out[i][j] = s.B
				case s.B:
					out[i][j] = s.A
				}
			}
		}
	}
	return out
}

// Covered gives every area whose holders are all away to one of people who is
// home: whoever has least that week, the earlier in people on a tie, so first
// of all somebody with the week off. Of two who share an area the one at home
// keeps it. covering[i] is whom area i is covered for, uuid.Nil for nobody.
// With nobody home everything stays as it is, and so does an area of settled
// (nil for none: one that is done, or was given by hand).
func Covered(holders [][]uuid.UUID, people []uuid.UUID, away map[uuid.UUID]bool, settled []bool) (now [][]uuid.UUID, covering []uuid.UUID) {
	now, covering = make([][]uuid.UUID, len(holders)), make([]uuid.UUID, len(holders))
	has := map[uuid.UUID]int{}
	stays := func(i int) bool { return settled != nil && settled[i] }
	for i, held := range holders {
		now[i] = slices.DeleteFunc(slices.Clone(held), func(id uuid.UUID) bool { return away[id] && !stays(i) })
		for _, id := range now[i] {
			has[id]++
		}
	}
	for i, held := range holders {
		if len(now[i]) > 0 || len(held) == 0 {
			continue
		}
		if to, ok := Lightest(people, has, away); ok {
			now[i], covering[i] = []uuid.UUID{to}, held[0]
			has[to]++
			continue
		}
		now[i] = slices.Clone(held)
	}
	return now, covering
}

// Lightest is who of people has least, the earlier on a tie; ok is false when
// everybody is away.
func Lightest(people []uuid.UUID, has map[uuid.UUID]int, away map[uuid.UUID]bool) (who uuid.UUID, ok bool) {
	for _, id := range people {
		if !away[id] && (!ok || has[id] < has[who]) {
			who, ok = id, true
		}
	}
	return who, ok
}

// AwayMost reports whether somebody away on days is gone for more than half
// of the days from from up to, not including, until: then there is not time
// enough left to do an area.
func AwayMost(days []DateRange, from, until time.Time) bool {
	gone, all := 0, 0
	for d := Day(from); d.Before(Day(until)); d = d.AddDate(0, 0, 1) {
		all++
		if slices.ContainsFunc(days, func(r DateRange) bool { return r.Contains(d) }) {
			gone++
		}
	}
	return gone*2 > all
}

// Settled is the order for the weeks from the next swap on, once living live
// there (in the order they moved in): who left is out, who is new comes in at
// the end. have is who has each area now, by area. The order is turned so
// that as few as possible have the same area twice running, and its week
// number starts at 0 again; changed is false when nobody came or went.
func Settled(people, living []uuid.UUID, have [][]uuid.UUID, share bool) (order []uuid.UUID, changed bool) {
	for _, id := range people {
		if slices.Contains(living, id) && !slices.Contains(order, id) {
			order = append(order, id)
		}
	}
	stay := len(order)
	for _, id := range living {
		if !slices.Contains(order, id) {
			order = append(order, id)
		}
	}
	if stay == len(people) && len(order) == stay {
		return people, false
	}
	return Turned(order, have, share), true
}

// Turned is people turned round to the place where, in week number 0, as few
// as possible keep an area of have.
func Turned(people []uuid.UUID, have [][]uuid.UUID, share bool) []uuid.UUID {
	best, kept := people, -1
	for r := range people {
		order := append(slices.Clone(people[r:]), people[:r]...)
		keep := 0
		for i, held := range Holders(order, len(have), 0, share) {
			for _, id := range held {
				if slices.Contains(have[i], id) {
					keep++
				}
			}
		}
		if kept < 0 || keep < kept {
			best, kept = order, keep
		}
	}
	return best
}

// Cleaning is a plan as it stands in its open week.
type Cleaning struct {
	Every    int // weeks between two swaps
	Share    bool
	Everyone bool // or only People
	// People is the order from the next swap on, with the number NextNo.
	People []uuid.UUID
	NextNo int
	Areas  int
	// Swaps is the first day after the open week.
	Swaps   time.Time
	Swapped map[string][]Swap // by the first day of their week
}

// Week is who has which area in one week of a plan, from On up to, not
// including, Until, and whom they cover for (uuid.Nil: nobody).
type Week struct {
	On, Until time.Time
	Holders   [][]uuid.UUID
	Covering  []uuid.UUID
}

// Order is the order from the next swap on for who lives there then, in the
// order they moved in, and the number of its first week.
func (c Cleaning) Order(living []uuid.UUID) (people []uuid.UUID, no int) {
	if !c.Everyone {
		chosen := slices.DeleteFunc(slices.Clone(living), func(id uuid.UUID) bool { return !slices.Contains(c.People, id) })
		if len(chosen) > 0 {
			living = chosen
		}
	}
	people, changed := Settled(c.People, living, Holders(c.People, c.Areas, c.NextNo-1, c.Share), c.Share)
	if changed {
		return people, 0
	}
	return people, c.NextNo
}

// Week is the plan's week that is ahead weeks after the open one: 1 is the
// next.
func (c Cleaning) Week(ahead int, living []uuid.UUID, away map[uuid.UUID][]DateRange) Week {
	people, no := c.Order(living)
	w := Week{On: Day(c.Swaps).AddDate(0, 0, (ahead-1)*7*max(c.Every, 1))}
	w.Until = w.On.AddDate(0, 0, 7*max(c.Every, 1))
	swaps := slices.DeleteFunc(slices.Clone(c.Swapped[w.On.Format(time.DateOnly)]), func(s Swap) bool {
		return !slices.Contains(people, s.A) || !slices.Contains(people, s.B)
	})
	w.Holders, w.Covering = Covered(Swapped(Holders(people, c.Areas, no+ahead-1, c.Share), swaps), people, AwayIn(people, away, w.On, w.Until), nil)
	return w
}

// AwayIn is who of people is away for most of the days from from to until.
func AwayIn(people []uuid.UUID, away map[uuid.UUID][]DateRange, from, until time.Time) map[uuid.UUID]bool {
	gone := map[uuid.UUID]bool{}
	for _, id := range people {
		if days := away[id]; len(days) > 0 && AwayMost(days, from, until) {
			gone[id] = true
		}
	}
	return gone
}

// FirstWeek is the first week of a plan made on today, of a household that
// swaps on day every so many weeks: from the last such day, so that this week
// counts. Where fewer than three days of it are left it is a longer one,
// which starts today.
func FirstWeek(today time.Time, day time.Weekday, every int) (on, swaps time.Time) {
	today = Day(today)
	on = today.AddDate(0, 0, -mod(int(today.Weekday())-int(day), 7))
	swaps = on.AddDate(0, 0, 7*max(every, 1))
	if swaps.Before(today.AddDate(0, 0, 3)) {
		on, swaps = today, swaps.AddDate(0, 0, 7)
	}
	return on, swaps
}

// SwapsOn is when a week that was to end on swaps ends once the household
// swaps on day: the nearest such day that is still to come.
func SwapsOn(swaps, today time.Time, day time.Weekday) time.Time {
	swaps = Day(swaps)
	on := swaps.AddDate(0, 0, mod(int(day)-int(swaps.Weekday())+3, 7)-3)
	for !on.After(Day(today)) {
		on = on.AddDate(0, 0, 7)
	}
	return on
}

// Passed says how many weeks of every weeks began from swaps up to today, and
// when the last of them did: 0 while today is before swaps.
func Passed(swaps, today time.Time, every int) (weeks int, on time.Time) {
	for next := Day(swaps); !next.After(Day(today)); next = next.AddDate(0, 0, 7*max(every, 1)) {
		weeks, on = weeks+1, next
	}
	return weeks, on
}

// WeekTurn is the id of the turn at area in the week that starts on on: the
// same wherever it is worked out.
func WeekTurn(area uuid.UUID, on time.Time) uuid.UUID {
	return uuid.NewSHA1(area, []byte(Day(on).Format(time.DateOnly)))
}

func mod(a, n int) int { return ((a % n) + n) % n }

func floorDiv(a, n int) int { return (a - mod(a, n)) / n }
