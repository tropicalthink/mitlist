package jobs

import (
	"context"
	"sort"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
)

// TestBigHouseListWeek (plans/067, D-55, D-59) plays a 40-person household's
// week of list sittings through the real list digest job, minute by minute,
// and counts the list pushes each person receives. Before 067 every sitting
// pushed the 39 others; now, past eight members, a list's digest goes at most
// once an hour and only to the people who follow it (opened it or added to
// it), and still tells every follower about every sitting.
//
// The house: four floors of ten, each with its floor's list; a shared
// Groceries list most people use and a Supplies list the rest use. Each
// person sits down twice a week, once on their floor's list and once on
// Groceries or Supplies, in the daytime; at the busy evening hour a few
// sittings on one list land within minutes of each other.
func TestBigHouseListWeek(t *testing.T) {
	house := newBigHouse()

	// Before: every household took the small-house path, as all did before
	// 067; the same job, told the house has eight members.
	before, _ := bigHouseWeek(house, models.BigHouseholdMembers)
	after, missed := bigHouseWeek(house, len(house.people))

	b, a := perPerson(before, house.people), perPerson(after, house.people)
	t.Logf("list pushes a person receives in a week, house of %d, %d sittings:\n"+
		"before: mean %.1f, median %d, most %d (total %d)\n"+
		"after:  mean %.1f, median %d, most %d (total %d)",
		len(house.people), len(house.sittings), b.mean, b.median, b.max, b.total, a.mean, a.median, a.max, a.total)
	assert.Zero(t, missed, "every follower hears of every sitting on their list")
	assert.Less(t, a.mean, b.mean/2, "fewer than half the pushes")
}

type bigHouseSitting struct {
	who  uuid.UUID
	list uuid.UUID
	at   time.Time
}

type bigHouse struct {
	group     uuid.UUID
	people    []uuid.UUID
	followers map[uuid.UUID][]uuid.UUID
	sittings  []bigHouseSitting
}

func newBigHouse() bigHouse {
	h := bigHouse{group: uuid.New(), followers: map[uuid.UUID][]uuid.UUID{}}
	floors := []uuid.UUID{uuid.New(), uuid.New(), uuid.New(), uuid.New()}
	groceries, supplies := uuid.New(), uuid.New()
	for i := 0; i < 40; i++ {
		p := uuid.New()
		h.people = append(h.people, p)
		floor := floors[i/10]
		shared := groceries
		if i%10 >= 7 {
			shared = supplies
		}
		h.followers[floor] = append(h.followers[floor], p)
		h.followers[shared] = append(h.followers[shared], p)
		// Monday 1 March 2027 (UTC household), two sittings in the day.
		day := 1 + (i*3)%7
		h.sittings = append(h.sittings,
			bigHouseSitting{p, floor, time.Date(2027, time.March, day, 8+(i*7)%12, (i*13)%60, 0, 0, time.UTC)},
			bigHouseSitting{p, shared, time.Date(2027, time.March, 1+(i*5+2)%7, 18, (i*11)%20, 0, 0, time.UTC)},
		)
	}
	return h
}

// bigHouseQueue is the list batches table and lists.digest_sent_at, as the
// queue's SQL and the job's claim, defer and delete leave them.
type bigHouseQueue struct {
	house   bigHouse
	members int
	pending map[uuid.UUID]*listNotificationBatch
	due     map[uuid.UUID]time.Time
	first   map[uuid.UUID]time.Time
	sitters map[uuid.UUID][]int
	sent    map[uuid.UUID]time.Time
}

func (q *bigHouseQueue) add(s bigHouseSitting, index int) {
	for id, b := range q.pending {
		if b.ActorID == s.who && b.ListID == s.list {
			b.ItemCount += 3
			q.due[id] = minTime(q.first[id].Add(30*time.Minute), s.at.Add(10*time.Minute))
			q.sitters[id] = append(q.sitters[id], index)
			return
		}
	}
	id := uuid.New()
	q.pending[id] = &listNotificationBatch{ID: id, GroupID: q.house.group, ActorID: s.who, ListID: s.list,
		ActorName: "Someone", ListName: "List", LastItemName: "Milk", ItemCount: 3, MemberCount: q.members}
	q.due[id], q.first[id] = s.at.Add(10*time.Minute), s.at
	q.sitters[id] = []int{index}
}

func (q *bigHouseQueue) ClaimDueListNotificationBatches(_ context.Context, now time.Time, _ int) ([]listNotificationBatch, error) {
	var out []listNotificationBatch
	for id, b := range q.pending {
		if !q.due[id].After(now) {
			c := *b
			c.TimeZone = "UTC"
			if at, ok := q.sent[b.ListID]; ok {
				c.DigestSentAt = &at
			}
			out = append(out, c)
		}
	}
	sort.Slice(out, func(i, j int) bool { return q.due[out[i].ID].Before(q.due[out[j].ID]) })
	return out, nil
}

func (q *bigHouseQueue) DeleteClaimedListNotificationBatch(_ context.Context, id uuid.UUID, _ time.Time) error {
	delete(q.pending, id)
	return nil
}

func (q *bigHouseQueue) DeferListNotificationBatch(_ context.Context, id uuid.UUID, _, until time.Time) error {
	if until.After(q.due[id]) {
		q.due[id] = until
	}
	return nil
}

func (q *bigHouseQueue) ListFollowers(_ context.Context, list uuid.UUID, _ time.Time) ([]uuid.UUID, error) {
	return q.house.followers[list], nil
}

func (q *bigHouseQueue) HeardToday(context.Context, uuid.UUID, uuid.UUID, time.Time) ([]uuid.UUID, error) {
	return nil, nil
}

func (q *bigHouseQueue) OpenedSince(context.Context, uuid.UUID, time.Time) ([]uuid.UUID, error) {
	return nil, nil
}

func (q *bigHouseQueue) MarkListDigestSent(_ context.Context, list uuid.UUID, at time.Time) error {
	q.sent[list] = at
	return nil
}

// bigHouseInbox counts each person's pushes, and which sittings each push
// told them about.
type bigHouseInbox struct {
	queue *bigHouseQueue
	got   map[uuid.UUID]int
	heard map[uuid.UUID]map[int]bool
	// told is, per list id, the sittings in its batches due right now.
	told map[string][]int
}

func (d *bigHouseInbox) DispatchToGroup(_ context.Context, _, actor uuid.UUID, _, _, _ string, payload models.NotificationPayload) error {
	var users []uuid.UUID
	for _, p := range d.queue.house.people {
		if p != actor {
			users = append(users, p)
		}
	}
	return d.DispatchToUsers(context.Background(), users, uuid.Nil, "", "", "", payload)
}

func (d *bigHouseInbox) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, _, _, _ string, payload models.NotificationPayload) error {
	for _, u := range users {
		d.got[u]++
		if d.heard[u] == nil {
			d.heard[u] = map[int]bool{}
		}
		for _, s := range d.told[payload.ID] {
			d.heard[u][s] = true
		}
	}
	return nil
}

// bigHouseWeek runs the week through the job, which sees the household as
// memberCount strong, and returns each person's pushes and how many times a
// follower did not hear of a sitting on their list.
func bigHouseWeek(house bigHouse, memberCount int) (map[uuid.UUID]int, int) {
	q := &bigHouseQueue{house: house, members: memberCount, pending: map[uuid.UUID]*listNotificationBatch{}, due: map[uuid.UUID]time.Time{},
		first: map[uuid.UUID]time.Time{}, sitters: map[uuid.UUID][]int{}, sent: map[uuid.UUID]time.Time{}}
	inbox := &bigHouseInbox{queue: q, got: map[uuid.UUID]int{}, heard: map[uuid.UUID]map[int]bool{}}
	job := &ListNotificationDigest{repo: q, dispatcher: inbox, log: logger.New("test")}
	// The sittings each list's due batches carry, so the inbox can tell what
	// a digest covered: the job delivers a list's due batches together.
	sittings := append([]bigHouseSitting(nil), house.sittings...)
	sort.SliceStable(sittings, func(i, j int) bool { return sittings[i].at.Before(sittings[j].at) })
	next := 0
	for at := time.Date(2027, time.March, 1, 0, 0, 0, 0, time.UTC); at.Before(time.Date(2027, time.March, 10, 0, 0, 0, 0, time.UTC)); at = at.Add(time.Minute) {
		for next < len(sittings) && !sittings[next].at.After(at) {
			q.add(sittings[next], next)
			next++
		}
		inbox.told = map[string][]int{}
		batches, _ := q.ClaimDueListNotificationBatches(context.Background(), at, 200)
		for _, b := range batches {
			inbox.told[b.ListID.String()] = append(inbox.told[b.ListID.String()], q.sitters[b.ID]...)
		}
		// The job claims the same due batches; the fake answers it again.
		job.RunAt(at)
	}
	missed := 0
	for i, s := range sittings {
		for _, f := range house.followers[s.list] {
			if f != s.who && !inbox.heard[f][i] {
				missed++
			}
		}
	}
	return inbox.got, missed
}

type pushStats struct {
	mean               float64
	median, max, total int
}

func perPerson(got map[uuid.UUID]int, people []uuid.UUID) pushStats {
	counts := make([]int, 0, len(people))
	s := pushStats{}
	for _, p := range people {
		counts = append(counts, got[p])
		s.total += got[p]
		if got[p] > s.max {
			s.max = got[p]
		}
	}
	sort.Ints(counts)
	s.median = counts[len(counts)/2]
	s.mean = float64(s.total) / float64(len(people))
	return s
}

func minTime(a, b time.Time) time.Time {
	if a.Before(b) {
		return a
	}
	return b
}
