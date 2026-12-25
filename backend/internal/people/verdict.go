// Package people answers the studio's back office (Staffroom) about who uses
// this server: how many, which of them are real, and one person at a time. It
// also sends the daily counts. All of it is off unless STAFFROOM_* is set.
//
// Nothing here reads or returns what a household wrote: no names of lists,
// items, expenses, notes, recipes, chores, households or people, no amounts,
// photos, tokens or network addresses. Only counts, dates and the account.
package people

import (
	"fmt"
	"slices"
	"time"
)

// This file is every rule about what we say of a person. A verdict is advice
// for whoever reads it. Nothing in the server acts on one.

// Is is what we say about a person.
type Is string

const (
	Real   Is = "real"   // has made a habit of it, or pays
	Trying Is = "trying" // started not long ago and is still around
	Early  Is = "early"  // too early to tell
	Quiet  Is = "quiet"  // has not been here for a while
	Test   Is = "test"   // an address or account made to test
	Spam   Is = "spam"   // looks made to abuse the service
	Ours   Is = "ours"   // the studio's own
)

// Verdicts in the order they are shown.
var Verdicts = []Is{Real, Trying, Early, Quiet, Test, Spam, Ours}

// Sureness of a verdict.
const (
	Sure   = "sure"
	Fairly = "fairly"
	Guess  = "guess"
)

const (
	day = 24 * time.Hour

	// earlyFor: younger than this says nothing about anybody, unless it is
	// already plain.
	earlyFor = 3 * day
	// A habit: used on this many different days, spread over at least a week.
	habitDays = 4
	habitSpan = 7 * day
	// Someone who lives with others and does things shows it sooner.
	sharedDays, sharedDeeds = 2, 3
	// Not seen for this long: someone who had a habit may be on holiday,
	// someone who only looked in has gone.
	quietAfterHabit = 30 * day
	quietAfterLook  = 14 * day

	// Accounts started within ten minutes of each other, either side.
	burstWindow = 10 * time.Minute
	burstOdd    = 10 // and at least burstTimes the usual
	burstTimes  = 6.0

	bigStorage  = 300 << 20 // of the 1 GB a household has
	manyInvites = 20
	manyHomes   = 8

	// spamAt is how much has to come together. No single sign reaches it.
	spamAt      = 4
	spamFairly  = 6
	spamRegular = 6 // for someone who otherwise looks regular
)

// Reason is one thing the verdict rests on, or that speaks against it.
type Reason struct {
	Text string `json:"text"`
	// Leans is the verdict it speaks for.
	Leans Is `json:"leans"`
}

// Verdict is what we say, how sure we are and why.
type Verdict struct {
	Is      Is       `json:"is"`
	Sure    string   `json:"sure,omitempty"`
	Reasons []Reason `json:"reasons"`
	// ByHand is set when a person said it; Rules is what the rules would say.
	ByHand bool `json:"by_hand"`
	Rules  Is   `json:"rules,omitempty"`
}

// Judge says what a person looks like. A label set by hand wins.
func Judge(s *Signals, now time.Time) Verdict {
	v := judge(s, now)
	if s.Label == "" {
		return v
	}
	return Verdict{
		Is: s.Label, Sure: Sure, ByHand: true, Rules: v.Is,
		Reasons: append([]Reason{{"Set by hand on " + s.LabelAt.Format("2 January 2006"), s.Label}}, v.Reasons...),
	}
}

func judge(s *Signals, now time.Time) Verdict {
	var (
		age     = now.Sub(s.Created)
		away    = now.Sub(s.LastSeen)
		deeds   = s.Items + s.Deeds
		shared  = s.LargestHome >= 2
		habit   = s.DaysSeen >= habitDays && s.LastSeen.Sub(s.Created) >= habitSpan
		settled = habit || (shared && s.DaysSeen >= sharedDays && deeds >= sharedDeeds)
		why     []Reason
		say     = func(leans Is, format string, args ...any) {
			why = append(why, Reason{fmt.Sprintf(format, args...), leans})
		}
		verdict = func(is Is, sure string) Verdict {
			// What speaks for the verdict comes first.
			slices.SortStableFunc(why, func(a, b Reason) int {
				return btoi(b.Leans == is) - btoi(a.Leans == is)
			})
			return Verdict{Is: is, Sure: sure, Reasons: why}
		}
	)

	// What speaks for a real person.
	if s.Paying {
		say(Real, "Pays for mitlist")
	}
	if s.DaysSeen > 1 {
		say(Real, "Used it on %d different days", s.DaysSeen)
	}
	if shared {
		say(Real, "Lives with %s", people(s.LargestHome-1))
	}
	if deeds > 0 {
		say(Real, "Added or did %s", things(deeds))
	}

	// What speaks for somebody looking in, or gone.
	switch {
	case away >= quietAfterLook:
		say(Quiet, "Last seen %s", ago(now, s.LastSeen))
	case age >= earlyFor:
		say(Trying, "Last seen %s", ago(now, s.LastSeen))
	}
	if s.DaysSeen <= 1 && age >= day {
		say(Quiet, "Never came back after the first day")
	}
	if age < earlyFor {
		say(Early, "Started %s", ago(now, s.Created))
	}

	// What speaks for a test.
	robot := s.Mailbox == MailboxRobot
	if robot {
		say(Test, "The address of a store's test robot")
	}
	if s.Mailbox == MailboxReserved {
		say(Test, "An address that cannot get mail (kept for examples)")
	}
	if s.TestName {
		say(Test, "The address reads like a test")
	}
	if s.Mailbox == MailboxOwn {
		say(Ours, "An address of the service itself")
	}

	spam := spamPoints(s, age, deeds, say)

	switch {
	case s.Mailbox == MailboxOwn:
		return verdict(Ours, Fairly)
	case s.Paying:
		return verdict(Real, Sure)
	case robot || s.Mailbox == MailboxReserved:
		return verdict(Test, Sure)
	case spam >= spamRegular || (spam >= spamAt && !settled):
		if spam >= spamFairly && !settled {
			return verdict(Spam, Fairly)
		}
		return verdict(Spam, Guess)
	case s.TestName && !settled:
		return verdict(Test, Guess)
	case settled && away < quietAfterHabit:
		if s.DaysSeen >= 2*habitDays || (shared && s.DaysSeen >= habitDays) {
			return verdict(Real, Sure)
		}
		return verdict(Real, Fairly)
	case settled:
		return verdict(Quiet, Sure)
	case age < earlyFor:
		return verdict(Early, "")
	case away >= quietAfterLook:
		return verdict(Quiet, Fairly)
	case s.DaysSeen >= 2:
		return verdict(Trying, Fairly)
	default:
		return verdict(Trying, Guess)
	}
}

// spamPoints adds up what abuse looks like. Each sign alone has honest
// explanations: a school class starts within minutes, careful people use
// throw-away addresses, half of everybody never comes back.
func spamPoints(s *Signals, age time.Duration, deeds int, say func(Is, string, ...any)) int {
	points := 0
	if s.Mailbox == MailboxThrowaway {
		points += 3
		say(Spam, "Uses a throw-away address")
	}
	if s.Burst >= burstOdd && float64(s.Burst) >= burstTimes*s.BurstUsual {
		// Never enough with an empty account alone: a good article sends a
		// crowd too, most of whom only look.
		points += 2
		say(Spam, "One of %d accounts started within 20 minutes", s.Burst)
	}
	if deeds == 0 && s.DaysSeen <= 1 && age >= day {
		points++
		say(Spam, "Never added a thing")
	}
	if s.StorageBytes >= bigStorage && deeds < 10 {
		points += 4
		say(Spam, "Stores %d MB of files and hardly anything else", s.StorageBytes>>20)
	}
	if s.Invites >= manyInvites && s.LargestHome < 2 {
		points += 3
		say(Spam, "Made %d invites that nobody took", s.Invites)
	}
	if s.HomesMade >= manyHomes && s.LargestHome < 2 {
		points += 2
		say(Spam, "Made %d households and lives alone in all of them", s.HomesMade)
	}
	return points
}

func btoi(b bool) int {
	if b {
		return 1
	}
	return 0
}

func people(n int) string {
	if n == 1 {
		return "one other person"
	}
	return fmt.Sprintf("%d other people", n)
}

func things(n int) string {
	if n == 1 {
		return "one thing"
	}
	return fmt.Sprintf("%d things", n)
}

// ago counts by the calendar, as the page's other dates do.
func ago(now, at time.Time) string {
	switch days := int(now.UTC().Truncate(day).Sub(at.UTC().Truncate(day)) / day); {
	case now.Sub(at) < time.Hour:
		return "within the last hour"
	case days == 0:
		return "today"
	case days == 1:
		return "yesterday"
	default:
		return fmt.Sprintf("%d days ago", days)
	}
}
