package choreschedule

import (
	"maps"
	"math/rand/v2"
	"slices"
	"time"

	"github.com/google/uuid"
)

// Assignment types: how a chore's next turn is given out.
const (
	AssignNone         = "no-assignment"
	AssignRandom       = "random"
	AssignLeastDone    = "who-least-did-first"
	AssignRoundRobin   = "round-robin"
	AssignAlphabetical = "in-alphabetical-order"
)

// RandIntN picks a random index below n; tests replace it.
var RandIntN = rand.IntN

// DefaultEffort is a chore's effort when nobody has said: a medium job.
const DefaultEffort = 2

// FairnessWindowDays is how far back "whoever has done least" looks.
const FairnessWindowDays = 30

// Share is a member's part of the household's work over the fairness
// window: the effort points of the turns they did, of the turns they hold
// open (already theirs to do), and what they owed, their even share of the
// work done on the days they were home (a member, and not away). Owing is
// shared out day by day, so the days someone was away are carried by those
// at home and leave no debt behind for anyone.
type Share struct {
	Points int
	Open   int
	Owed   float64
}

// Balance is how far ahead of their share a member is (behind when
// negative), counting the turns they already hold.
func (s Share) Balance() float64 {
	return float64(s.Points+s.Open) - s.Owed
}

// lighter reports whether a is further behind their share than b.
func (a Share) lighter(b Share) bool {
	return a.Balance() < b.Balance()-1e-9
}

// PickAssignee chooses who takes a chore's next turn. order is the rotation
// and current the index of the member up next in it; shares is each member's
// recent work (who-least-did-first only); away holds the members away on the
// turn's due day, who are passed over unless everyone is away. It returns the
// assignee and the rotation index to store after them. order must not be
// empty.
//
//   - random: anyone in the rotation who is home; the index stays.
//   - who-least-did-first: whoever is furthest behind their share of the
//     work (Share), the first from the member up next on a tie; the index
//     moves past them. Someone back from a holiday owes nothing for the days
//     away, so they take their turns again without taking every turn.
//   - anything else (round-robin, alphabetical): the member up next who is
//     home; the index moves past them, so someone away misses their turn
//     rather than finding it waiting.
func PickAssignee(assignmentType string, order []uuid.UUID, current int, shares map[uuid.UUID]Share, away map[uuid.UUID]bool) (uuid.UUID, int) {
	if current < 0 || current >= len(order) {
		current = 0
	}
	home := make([]int, 0, len(order))
	for step := range order {
		i := (current + step) % len(order)
		if !away[order[i]] {
			home = append(home, i)
		}
	}
	if len(home) == 0 {
		for step := range order {
			home = append(home, (current+step)%len(order))
		}
	}
	switch assignmentType {
	case AssignRandom:
		return order[home[RandIntN(len(home))]], current
	case AssignLeastDone:
		chosen := home[0]
		for _, i := range home[1:] {
			if shares[order[i]].lighter(shares[order[chosen]]) {
				chosen = i
			}
		}
		return order[chosen], (chosen + 1) % len(order)
	default:
		chosen := home[0]
		return order[chosen], (chosen + 1) % len(order)
	}
}

// DateRange is a run of household days, both ends included.
type DateRange struct {
	Start, End time.Time
}

// Day is t's calendar date in its own location, as a UTC midnight.
func Day(t time.Time) time.Time {
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, time.UTC)
}

// Contains reports whether the day of t falls in the range.
func (r DateRange) Contains(t time.Time) bool {
	d := Day(t)
	return !d.Before(Day(r.Start)) && !d.After(Day(r.End))
}

// AfterDay is every day after day: when someone whose last day it is is gone.
func AfterDay(day time.Time) DateRange {
	gone := day.AddDate(0, 0, 1)
	return DateRange{Start: gone, End: gone.AddDate(100, 0, 0)}
}

// Presence is when a member could do chores: from the day they joined, less
// their time away.
type Presence struct {
	Joined time.Time
	Away   []DateRange
}

// Done is a turn done: by whom, on which household day, worth how many
// effort points.
type Done struct {
	Day    time.Time
	By     uuid.UUID
	Points int
}

// OpenTurn is a turn handed out and not done yet, due on Due's day.
type OpenTurn struct {
	Chore  uuid.UUID
	By     uuid.UUID
	Due    time.Time
	Points int
}

// Household is what fair picks in a household are made from, as it was read:
// before anyone needs to know what day it is there (see Ledger).
type Household struct {
	Zone    string // its time zone
	Members map[uuid.UUID]Presence
	Away    []Holiday
	Done    []Done
	Open    []OpenTurn
}

// Has says whether id lives there now.
func (h *Household) Has(id uuid.UUID) bool {
	_, here := h.Members[id]
	return here
}

// Living is who lives there, in the order they moved in.
func (h *Household) Living() []uuid.UUID {
	ids := slices.Collect(maps.Keys(h.Members))
	slices.SortFunc(ids, func(a, b uuid.UUID) int {
		if c := h.Members[a].Joined.Compare(h.Members[b].Joined); c != 0 {
			return c
		}
		return slices.Compare(a[:], b[:])
	})
	return ids
}

// Aways is when each member is away.
func (h *Household) Aways() map[uuid.UUID][]DateRange {
	away := map[uuid.UUID][]DateRange{}
	for id, p := range h.Members {
		if len(p.Away) > 0 {
			away[id] = slices.Clone(p.Away)
		}
	}
	for _, a := range h.Away {
		if h.Has(a.Of) {
			away[a.Of] = append(away[a.Of], a.Days)
		}
	}
	return away
}

// Holiday is time away of a member's.
type Holiday struct {
	Of   uuid.UUID
	Days DateRange
}

// AwayOn is the household once user is away on days, instead of any time away
// of theirs that had not ended by then.
func (h *Household) AwayOn(user uuid.UUID, days DateRange) {
	kept := h.Away[:0:0]
	for _, a := range h.Away {
		if a.Of == user && !a.Days.End.Before(days.Start) {
			if !a.Days.Start.Before(days.Start) {
				continue
			}
			a.Days.End = days.Start.AddDate(0, 0, -1)
		}
		kept = append(kept, a)
	}
	h.Away = append(kept, Holiday{Of: user, Days: days})
}

// LeavingOn is the household once user's last day in it is day.
func (h *Household) LeavingOn(user uuid.UUID, day time.Time) {
	if p, here := h.Members[user]; here {
		p.Away = []DateRange{AfterDay(day)}
		h.Members[user] = p
	}
}

// ReadBack is how far back a Household has to be read for the ledger of today
// or of any day of the week before it, wherever the household is.
const ReadBack = FairnessWindowDays + 9

// Ledger is the household's ledger for the window ending on today (a time in
// its zone).
func (h *Household) Ledger(today time.Time) *Ledger {
	l := NewLedger(today)
	for id, p := range h.Members {
		l.Members[id] = Presence{Joined: p.Joined.In(today.Location()), Away: slices.Clone(p.Away)}
	}
	for _, a := range h.Away {
		if p, ok := l.Members[a.Of]; ok && !a.Days.End.Before(l.First) {
			p.Away = append(p.Away, a.Days)
			l.Members[a.Of] = p
		}
	}
	for _, d := range h.Done {
		if !d.Day.Before(l.First) {
			l.Done = append(l.Done, d)
		}
	}
	l.Open = slices.Clone(h.Open)
	return l
}

// Ledger is a household's recent work, the turns it has open and its
// members' presence over the fairness window ending on Last: what a fair
// pick reads.
type Ledger struct {
	First, Last time.Time
	Members     map[uuid.UUID]Presence
	Done        []Done
	Open        []OpenTurn
}

// NewLedger starts an empty ledger for the window ending on today's date.
func NewLedger(today time.Time) *Ledger {
	last := Day(today)
	return &Ledger{
		First:   last.AddDate(0, 0, 1-FairnessWindowDays),
		Last:    last,
		Members: map[uuid.UUID]Presence{},
	}
}

// Add records a turn done (one being completed right now, say).
func (l *Ledger) Add(by uuid.UUID, day time.Time, points int) {
	if l == nil {
		return
	}
	l.Done = append(l.Done, Done{Day: day, By: by, Points: points})
}

// Home reports whether the member could do chores on day.
func (l *Ledger) Home(id uuid.UUID, day time.Time) bool {
	p, ok := l.Members[id]
	if !ok || Day(day).Before(Day(p.Joined)) {
		return false
	}
	for _, r := range p.Away {
		if r.Contains(day) {
			return false
		}
	}
	return true
}

// AwayOn returns the members away on day.
func (l *Ledger) AwayOn(day time.Time) map[uuid.UUID]bool {
	away := map[uuid.UUID]bool{}
	if l == nil {
		return away
	}
	for id, p := range l.Members {
		for _, r := range p.Away {
			if r.Contains(day) {
				away[id] = true
				break
			}
		}
	}
	return away
}

// Shares works out each member's Share over the window: each day's work by
// current members, done or handed out and due that day, is owed evenly by
// the members home that day (by all of them when nobody was). Counting the
// turns handed out keeps someone away, who holds none, from looking idle:
// they owe their part of the turns due once they are back.
func (l *Ledger) Shares() map[uuid.UUID]Share {
	return l.SharesFor(uuid.Nil)
}

// SharesFor is Shares for picking the next turn of choreID: that chore's
// own open turn is the one being handed on, so it is not counted.
func (l *Ledger) SharesFor(choreID uuid.UUID) map[uuid.UUID]Share {
	shares := map[uuid.UUID]Share{}
	if l == nil {
		return shares
	}
	for id := range l.Members {
		shares[id] = Share{}
	}
	work := map[time.Time]int{}
	for _, o := range l.Open {
		if s, ok := shares[o.By]; ok && o.Chore != choreID {
			s.Open += o.Points
			shares[o.By] = s
			work[Day(o.Due)] += o.Points
		}
	}
	for _, d := range l.Done {
		day := Day(d.Day)
		if _, ok := l.Members[d.By]; !ok || day.Before(l.First) || day.After(l.Last) {
			continue
		}
		work[day] += d.Points
		s := shares[d.By]
		s.Points += d.Points
		shares[d.By] = s
	}
	for day, points := range work {
		var home []uuid.UUID
		for id := range l.Members {
			if l.Home(id, day) {
				home = append(home, id)
			}
		}
		if len(home) == 0 {
			for id := range l.Members {
				home = append(home, id)
			}
		}
		each := float64(points) / float64(len(home))
		for _, id := range home {
			s := shares[id]
			s.Owed += each
			shares[id] = s
		}
	}
	return shares
}
