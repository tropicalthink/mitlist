package choreschedule

import (
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/google/uuid"
)

// What a household's own doing may lead the app to offer about a chore. At
// most one is offered at a time, with its reason, and nothing changes until
// somebody says yes.
const (
	// OfferPutAway: nobody has done it for so long that it is no part of life
	// here.
	OfferPutAway = "put_away"
	// OfferRhythm: it gets done, but every EveryDays days, not as planned.
	OfferRhythm = "rhythm"
	// OfferWeekday: it gets done on the same day of the week, another than the
	// plan says.
	OfferWeekday = "weekday"
	// OfferMine: the reader is the one who always does it. Only they are asked,
	// and only while they do no more than their share: the app never helps to
	// make one person's double load official.
	OfferMine = "mine"
)

const (
	// LearnDays is how far back Learn looks.
	LearnDays = 70
	// offerRest is how long a household is left in peace after it answered an
	// offer, whatever the answer.
	offerRest = 7 * 24 * time.Hour
	// neverDays without a first time, or givenUpDays since the last, before a
	// chore is offered to be put away.
	neverDays   = 35
	givenUpDays = 56
)

// Mark is one time a chore was done, in the household's zone: the turn it
// was, whose, and who did it.
type Mark struct {
	By, Turn, Holder uuid.UUID
	At               time.Time
}

// Plan is a chore as Learn needs to know it.
type Plan struct {
	ID         uuid.UUID
	Name       string
	Rule       Rule
	Assignment string
	// People are who it goes round to.
	People []uuid.UUID
	Active bool
	// Since is when the plan was last changed: what was done before says
	// nothing about it.
	Since time.Time
	// Marks are the times it was done, oldest first.
	Marks []Mark
	// Declined are the offers waved away, for good; AnsweredAt when one was
	// last answered.
	Declined   []string
	AnsweredAt *time.Time
}

// Offer is what Learn found, and the reason in numbers.
type Offer struct {
	Kind string `json:"kind"`
	// EveryDays is the real rhythm (OfferRhythm).
	EveryDays int `json:"every_days,omitempty"`
	// Weekday is the real day (OfferWeekday): "sunday".
	Weekday string `json:"weekday,omitempty"`
	// Times is how many times in a row or of late it was so.
	Times int `json:"times,omitempty"`
	// QuietDays is how long nobody has done it (OfferPutAway).
	QuietDays int `json:"quiet_days,omitempty"`
}

// DeclinedAs is how a "no" to an offer of kind by reader is kept. "Mine" is
// asked of one person, so their no is only theirs.
func DeclinedAs(kind string, reader uuid.UUID) string {
	if kind == OfferMine {
		return kind + ":" + reader.String()
	}
	return kind
}

// Learn looks at how a household really does its chores and returns the one
// change worth offering reader now, and the chore it is about; ok is false
// when there is none, which is most of the time. shares is each member's
// share of the work (Ledger.Shares).
func Learn(plans []Plan, reader uuid.UUID, shares map[uuid.UUID]Share, now time.Time) (chore uuid.UUID, offer Offer, ok bool) {
	lately := 0
	for _, p := range plans {
		if p.AnsweredAt != nil && now.Sub(*p.AnsweredAt) < offerRest {
			return uuid.Nil, Offer{}, false
		}
		for _, m := range p.Marks {
			if now.Sub(m.At) < 14*24*time.Hour {
				lately++
			}
		}
	}
	// A household that does nothing at all just now is away or busy, and one
	// that has only begun has no habits yet.
	if lately < 3 {
		return uuid.Nil, Offer{}, false
	}
	rank := map[string]int{OfferRhythm: 0, OfferWeekday: 1, OfferPutAway: 2, OfferMine: 3}
	sorted := slices.Clone(plans)
	sort.SliceStable(sorted, func(i, j int) bool { return sorted[i].ID.String() < sorted[j].ID.String() })
	for _, p := range sorted {
		found := learnOne(p, reader, shares, now)
		if found == nil {
			continue
		}
		if !ok || rank[found.Kind] < rank[offer.Kind] {
			chore, offer, ok = p.ID, *found, true
		}
	}
	return chore, offer, ok
}

func learnOne(p Plan, reader uuid.UUID, shares map[uuid.UUID]Share, now time.Time) *Offer {
	planned := periodDays(p.Rule)
	if !p.Active || planned == 0 {
		return nil
	}
	asked := func(kind string) bool { return slices.Contains(p.Declined, DeclinedAs(kind, reader)) }

	// One mark a day: ticked twice on one evening is one time.
	var marks []Mark
	for _, m := range p.Marks {
		m.At = m.At.In(now.Location())
		if m.At.Before(p.Since) {
			continue
		}
		if n := len(marks); n > 0 && Day(marks[n-1].At).Equal(Day(m.At)) {
			marks[n-1] = m
			continue
		}
		marks = append(marks, m)
	}

	// Never done since it was planned, it was a good idea on the first day; one
	// that has been done is real, and gets twice the time.
	quietSince, enough := p.Since, max(neverDays, 3*planned)
	if n := len(p.Marks); n > 0 {
		enough = max(givenUpDays, 4*planned)
		if p.Marks[n-1].At.After(quietSince) {
			quietSince = p.Marks[n-1].At
		}
	}
	if quiet := daysFrom(quietSince, now); quiet >= enough {
		if asked(OfferPutAway) || Collected(p.Name) {
			return nil
		}
		return &Offer{Kind: OfferPutAway, QuietDays: quiet}
	}

	if days := realRhythm(marks, planned); days > 0 && len(p.Rule.PeriodConfig) < 2 && !asked(OfferRhythm) {
		return &Offer{Kind: OfferRhythm, EveryDays: days, Times: len(marks)}
	}
	if day, times := realWeekday(marks, p.Rule); day != "" && !asked(OfferWeekday) && !Collected(p.Name) {
		return &Offer{Kind: OfferWeekday, Weekday: day, Times: times}
	}
	if times := always(marks, reader); times > 0 && len(p.People) > 1 && slices.Contains(p.People, reader) &&
		p.Assignment != AssignNone && !asked(OfferMine) && noMoreThanTheirShare(shares, reader) {
		return &Offer{Kind: OfferMine, Times: times}
	}
	return nil
}

// periodDays is about how many days lie between two turns by the plan; 0 for
// a chore without a rhythm of days.
func periodDays(r Rule) int {
	n := max(r.Interval, 1)
	switch NormalizeFrequency(r.Frequency) {
	case FrequencyDaily:
		return n
	case FrequencyWeekly:
		return max(7*n/max(len(r.PeriodConfig), 1), 1)
	case FrequencyMonthly:
		return 30 * n
	case FrequencyYearly:
		return 365 * n
	}
	return 0
}

// realRhythm is the days between two times it is done, where that is steady
// and clearly not what is planned; else 0. Four gaps over three weeks at the
// least, and all but one in five of them near the middle one.
func realRhythm(marks []Mark, planned int) int {
	if len(marks) > 9 {
		marks = marks[len(marks)-9:]
	}
	if len(marks) < 5 || daysFrom(marks[0].At, marks[len(marks)-1].At) < 21 {
		return 0
	}
	gaps := make([]int, 0, len(marks)-1)
	for i := 1; i < len(marks); i++ {
		gaps = append(gaps, daysFrom(marks[i-1].At, marks[i].At))
	}
	middle := slices.Clone(gaps)
	slices.Sort(middle)
	real := middle[len(middle)/2]
	if len(middle)%2 == 0 {
		real = (middle[len(middle)/2-1] + middle[len(middle)/2]) / 2
	}
	near := 0
	for _, g := range gaps {
		if off := g - real; max(off, -off)*10 <= max(real*3, 10) {
			near++
		}
	}
	if near*5 < len(gaps)*4 {
		return 0
	}
	// Weeks and months are what people say: nine of them out of ten mean
	// "every two weeks" by 13 days or 15.
	for _, round := range []int{7, 14, 21, 30} {
		if off := round - real; max(off, -off) <= round/14+1 && real > 5 {
			real = round
			break
		}
	}
	if real*10 < planned*13 && real*10 > planned*7 {
		return 0
	}
	// A week that takes ten days may be a few late ones in a row: that is
	// offered after six weeks of it, not after four.
	if real*10 < planned*16 && daysFrom(marks[0].At, marks[len(marks)-1].At) < 40 {
		return 0
	}
	return max(real, 1)
}

var weekdays = [...]string{"sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"}

// realWeekday is the day of the week the last five times or more fell on, when
// a weekly chore is planned for another; else "".
func realWeekday(marks []Mark, r Rule) (day string, times int) {
	if NormalizeFrequency(r.Frequency) != FrequencyWeekly || len(r.PeriodConfig) != 1 || len(marks) < 5 {
		return "", 0
	}
	last := marks[len(marks)-1].At.Weekday()
	for i := len(marks) - 1; i >= 0 && marks[i].At.Weekday() == last; i-- {
		times++
	}
	// Always the day before is a chore done in good time, not another day.
	if times < 5 || weekdays[last] == r.PeriodConfig[0] || weekdays[(last+1)%7] == r.PeriodConfig[0] {
		return "", 0
	}
	return weekdays[last], times
}

// always is how many times running who did it, when that is the last six or
// more over four weeks; else 0.
func always(marks []Mark, who uuid.UUID) int {
	times, since := 0, time.Time{}
	for i := len(marks) - 1; i >= 0 && marks[i].By == who; i-- {
		times, since = times+1, marks[i].At
	}
	if times < 6 || daysFrom(since, marks[len(marks)-1].At) < 28 {
		return 0
	}
	return times
}

func noMoreThanTheirShare(shares map[uuid.UUID]Share, who uuid.UUID) bool {
	s, known := shares[who]
	return known && float64(s.Points) <= s.Owed*1.15
}

func daysFrom(a, b time.Time) int {
	return int(Day(b.In(a.Location())).Sub(Day(a)).Hours()/24 + 0.5)
}

// AnsweredRule is rule after a yes to offer.
func AnsweredRule(rule Rule, offer Offer) Rule {
	switch offer.Kind {
	case OfferRhythm:
		day := []string{}
		if NormalizeFrequency(rule.Frequency) == FrequencyWeekly && len(rule.PeriodConfig) == 1 {
			day = rule.PeriodConfig
		}
		switch n := offer.EveryDays; {
		case n%7 == 0:
			rule.Frequency, rule.Interval, rule.PeriodConfig = FrequencyWeekly, n/7, day
		case n == 30:
			rule.Frequency, rule.Interval, rule.PeriodConfig = FrequencyMonthly, 1, []string{}
		default:
			rule.Frequency, rule.Interval, rule.PeriodConfig = FrequencyDaily, n, []string{}
		}
	case OfferWeekday:
		rule.PeriodConfig = []string{offer.Weekday}
	}
	return rule
}

// IsWeekday reports whether day names a day of the week as a plan does.
func IsWeekday(day string) bool { return slices.Contains(weekdays[:], day) }

// JustDone reports whether a turn due on due comes back too soon after the
// chore was done: a weekly chore with a day of its own, done late, would
// otherwise be due again a day or two later. Less than half its time has gone
// by then, so it waits for the day after that. A chore somebody comes for
// (the bins) keeps its day whatever happened: it is collected all the same.
func JustDone(rule Rule, name string, done, due time.Time) bool {
	return NormalizeFrequency(rule.Frequency) == FrequencyWeekly && len(rule.PeriodConfig) == 1 &&
		daysFrom(done, due)*2 < 7*max(rule.Interval, 1) && !Collected(name)
}

// collectedWords name what is put out for somebody to fetch, in the app's
// languages: the words of the app's own "bins" (chore_catalog.dart), and a few
// more.
var collectedWords = []string{
	"bin", "bins", "trash", "garbage", "rubbish", "müll", "abfall", "mülltonne", "mülleimer", "biomüll",
	"restmüll", "hausmüll", "biotonne", "tonne", "compost", "kompost", "wheelie", "gft", "vuilnis",
	"afval", "kliko", "poubelle", "poubelles", "ordures", "basura", "recycling", "altpapier", "papiermüll",
	"reciclaje",
}

// Fetched reports whether a chore that came due on due is gone by now (times in
// the household's zone): the bins are collected on their day whether or not
// somebody put them out, so once it is over the next turn is the one to do.
func Fetched(name, frequency string, due, now time.Time) bool {
	switch NormalizeFrequency(frequency) {
	case "weekly", "monthly":
		return Day(due).Before(Day(now)) && Collected(name)
	}
	return false
}

// Collected reports whether a chore puts something out for somebody to fetch.
func Collected(name string) bool {
	for _, word := range strings.FieldsFunc(strings.ToLower(name), func(r rune) bool {
		return r == ' ' || r == '-' || r == '/' || r == ',' || r == '\'' || r == '’'
	}) {
		if slices.Contains(collectedWords, word) {
			return true
		}
	}
	return false
}

// SwapTurns has a and b change places in the order of a rotation: whoever
// does a turn that was another's has done their own next one, and the other
// comes up in their stead. The order is changed in place.
func SwapTurns(order []uuid.UUID, a, b uuid.UUID) {
	i, j := slices.Index(order, a), slices.Index(order, b)
	if i >= 0 && j >= 0 {
		order[i], order[j] = order[j], order[i]
	}
}
