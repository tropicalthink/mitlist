package jobs

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
)

// TestDailyLoopWeek (plans/067 T1, T2) plays one typical household's week in
// eight time zones through the real jobs, hour by hour, and counts the pushes
// its members receive and how many land in their night (22:00-07:00). It
// prints the same count under the rules before 067, which it models: chore
// reminders, one per turn, from a daily 09:00 UTC run for turns due within a
// day; the weekly summary at Monday 09:00 UTC; a repeating bill written on the
// first hourly run after its household midnight; housemates' digests ten
// minutes after their burst, day or night.
//
// The household: three people; each has three chore turns a week, two of
// them on one day; housemates add to lists in five sittings, expenses in
// three and plan meals once (one of each late in the evening); a weekly
// repeating bill; the weekly summary.
func TestDailyLoopWeek(t *testing.T) {
	zones := []string{"Europe/Berlin", "Europe/London", "America/New_York", "America/Los_Angeles",
		"America/Sao_Paulo", "Asia/Kolkata", "Asia/Tokyo", "Australia/Sydney"}
	var rows []string
	var beforeTotal, beforeQuiet, afterTotal, afterQuiet int
	for _, zone := range zones {
		before := dailyLoopBefore(zone)
		after := dailyLoopAfter(t, zone)
		bq, aq := quietCount(before, zone), quietCount(after, zone)
		rows = append(rows, fmt.Sprintf("%-20s before %2d pushes, %2d at night | after %2d pushes, %2d at night", zone, len(before), bq, len(after), aq))
		beforeTotal += len(before)
		beforeQuiet += bq
		afterTotal += len(after)
		afterQuiet += aq
		assert.Zero(t, aq, "%s: no automatic push at night", zone)
		assert.LessOrEqual(t, len(after), len(before), zone)
	}
	t.Logf("pushes the household receives in a typical week (3 people):\n%s\nall zones: before %d (%d at night, %.0f%%), after %d (%d at night)",
		strings.Join(rows, "\n"), beforeTotal, beforeQuiet, 100*float64(beforeQuiet)/float64(beforeTotal), afterTotal, afterQuiet)
}

var loopPeople = []uuid.UUID{uuid.MustParse("00000000-0000-4000-8000-00000000000a"), uuid.MustParse("00000000-0000-4000-8000-00000000000b"), uuid.MustParse("00000000-0000-4000-8000-00000000000c")}

// The week, Monday 1 March 2027, in the household's zone.
func loopDay(zone string, day int, hour, minute int) time.Time {
	return time.Date(2027, time.March, day, hour, minute, 0, 0, householdtime.Location(zone))
}

// Chore turns: person, day of March.
var loopTurns = []struct {
	who  int
	day  int
	name string
}{{0, 1, "Bins"}, {0, 1, "Dishes"}, {0, 4, "Hoover"}, {1, 2, "Bathroom"}, {1, 6, "Plants"}, {1, 6, "Laundry"}, {2, 3, "Kitchen"}, {2, 7, "Recycling"}, {2, 7, "Fridge"}}

// Housemates' sittings: who, day, hour, minute, kind ("list", "expense", "meal").
var loopSittings = []struct {
	who, day, hour, minute int
	kind                   string
}{
	{0, 1, 8, 10, "list"}, {1, 2, 12, 30, "list"}, {2, 3, 18, 40, "list"}, {0, 5, 21, 50, "list"}, {1, 6, 23, 20, "list"},
	{0, 2, 13, 0, "expense"}, {2, 4, 20, 15, "expense"}, {1, 5, 22, 40, "expense"},
	{2, 7, 19, 30, "meal"},
}

// pushes received: the time each landed on someone's phone.
func dailyLoopBefore(zone string) []time.Time {
	var got []time.Time
	// Chore reminders: daily 09:00 UTC, every unreminded turn due within 24h.
	for _, turn := range loopTurns {
		due := loopDay(zone, turn.day, 0, 0)
		for d := -2; d <= 9; d++ {
			run := time.Date(2027, time.February, 28+d, 9, 0, 0, 0, time.UTC)
			if !due.After(run.Add(24 * time.Hour)) {
				got = append(got, run)
				break
			}
		}
	}
	// Weekly summary, Monday 09:00 UTC, to all three.
	for range loopPeople {
		got = append(got, time.Date(2027, time.March, 1, 9, 0, 0, 0, time.UTC))
	}
	// Weekly bill due Wednesday: the first hourly run at or after its midnight.
	bill := loopDay(zone, 3, 0, 0)
	run := bill.Truncate(time.Hour)
	if run.Before(bill) {
		run = run.Add(time.Hour)
	}
	for range loopPeople {
		got = append(got, run)
	}
	// Digests: ten minutes after the burst, to the other two.
	for _, s := range loopSittings {
		at := loopDay(zone, s.day, s.hour, s.minute).Add(10 * time.Minute)
		got = append(got, at, at)
	}
	return got
}

type loopRecorder struct {
	at  time.Time
	got []time.Time
}

func (r *loopRecorder) DispatchToGroup(_ context.Context, _, actor uuid.UUID, _, _, _ string, _ models.NotificationPayload) error {
	for _, p := range loopPeople {
		if p != actor {
			r.got = append(r.got, r.at)
		}
	}
	return nil
}

func (r *loopRecorder) DispatchToGroupNow(ctx context.Context, group, actor uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	return r.DispatchToGroup(ctx, group, actor, nType, title, body, payload)
}

func (r *loopRecorder) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, _, _, _ string, _ models.NotificationPayload) error {
	for range users {
		r.got = append(r.got, r.at)
	}
	return nil
}

type loopWeeklyRepo struct{ zone string }

func (r loopWeeklyRepo) ListWeeklyActivity(context.Context, time.Time) ([]groupActivity, error) {
	return []groupActivity{{GroupID: uuid.Nil, Count: 20, TimeZone: r.zone}}, nil
}

func (r loopWeeklyRepo) WeekStory(context.Context, uuid.UUID, time.Time, string) (models.WeekStory, error) {
	return models.WeekStory{ChoresDone: 9, ItemsBought: 20}, nil
}

func (r loopWeeklyRepo) ListGroupMembers(context.Context, uuid.UUID) ([]uuid.UUID, error) {
	return loopPeople, nil
}

func (r loopWeeklyRepo) GetUserPreference(_ context.Context, u, g uuid.UUID) (*models.NotificationPreference, error) {
	return models.DefaultNotificationPreference(u, g), nil
}

type loopBillRepo struct{ next time.Time }

func (r *loopBillRepo) ListHouseholdMembers(context.Context, uuid.UUID) ([]householdMember, error) {
	return nil, nil
}

func (r *loopBillRepo) ListDueRecurringExpenses(context.Context, time.Time) ([]dueRecurringExpense, error) {
	return nil, nil
}

func (r *loopBillRepo) ProcessRecurringExpense(_ context.Context, _ *models.Expense, _ []models.Split, _ uuid.UUID, _, nextDue time.Time, _ int) error {
	r.next = nextDue
	return nil
}

func dailyLoopAfter(t *testing.T, zone string) []time.Time {
	rec := &loopRecorder{}
	log := logger.New("test")
	group := uuid.New()

	var turns []choreTurn
	for _, turn := range loopTurns {
		turns = append(turns, turnDue(loopPeople[turn.who], group, turn.name, loopDay(zone, turn.day, 0, 0), zone))
	}
	chores := &ChoreReminder{repo: newFakeChoreTurns(turns...), dispatcher: rec, log: log}
	summary := &WeeklySummary{repo: loopWeeklyRepo{zone}, dispatcher: rec, log: log}
	bills := &loopBillRepo{next: loopDay(zone, 3, 0, 0)}
	billJob := &RecurringExpenseJob{repo: bills, dispatcher: rec, log: log}

	// Hourly jobs across the week, with a day either side for every zone.
	for at := time.Date(2027, time.February, 27, 0, 0, 0, 0, time.UTC); at.Before(time.Date(2027, time.March, 10, 0, 0, 0, 0, time.UTC)); at = at.Add(time.Hour) {
		rec.at = at
		chores.RunAt(at)
		// One Monday: the week's.
		if at.Before(time.Date(2027, time.March, 4, 0, 0, 0, 0, time.UTC)) {
			summary.RunAt(at)
		}
		if !bills.next.After(loopDay(zone, 3, 23, 59)) {
			re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
				ID: uuid.New(), GroupID: group, PayerID: loopPeople[0], Amount: 4000,
				Description: "Cleaner", Currency: "EUR", Frequency: "weekly", IsActive: true, NextDue: bills.next,
			}, TimeZone: zone}
			if err := billJob.processRecurringExpense(context.Background(), re, at); err != nil {
				t.Fatal(err)
			}
		}
	}

	// Digests: the digest jobs run every minute; a batch is due ten minutes
	// after its burst, and run again whenever it is deferred.
	for _, s := range loopSittings {
		due := loopDay(zone, s.day, s.hour, s.minute).Add(10 * time.Minute)
		for tries := 0; tries < 3; tries++ {
			rec.at = due
			var deferred map[uuid.UUID]time.Time
			id := uuid.New()
			if s.kind == "list" {
				repo := &fakeListDigestRepo{batches: []listNotificationBatch{{ID: id, GroupID: group, ActorID: loopPeople[s.who],
					ListName: "Groceries", LastItemName: "Milk", ItemCount: 3, TimeZone: zone}}}
				(&ListNotificationDigest{repo: repo, dispatcher: rec, log: log}).RunAt(due)
				deferred = repo.deferred
			} else {
				nType := models.NotificationTypeExpenseCreated
				if s.kind == "meal" {
					nType = models.NotificationTypeMealPlanChanged
				}
				repo := &fakeActivityDigestRepo{batches: []activityNotificationBatch{{ID: id, GroupID: group, ActorID: loopPeople[s.who],
					Type: nType, ItemCount: 1, TimeZone: zone}}}
				(&ActivityNotificationDigest{repo: repo, dispatcher: rec, log: log}).RunAt(due)
				deferred = repo.deferred
			}
			next, ok := deferred[id]
			if !ok {
				break
			}
			due = next
		}
	}
	return rec.got
}

func quietCount(pushes []time.Time, zone string) int {
	n := 0
	for _, at := range pushes {
		if householdtime.Quiet(at.In(householdtime.Location(zone))) {
			n++
		}
	}
	return n
}
