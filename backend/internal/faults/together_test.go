package faults

import (
	"encoding/json"
	"fmt"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// noServerErrors fails when any of the phones was answered with a 5xx, or
// not at all.
func noServerErrors(t *testing.T, people []*phone) {
	t.Helper()
	for _, p := range people {
		p.seen.Range(func(status, count any) bool {
			if s := status.(int); s == 0 || s >= 500 {
				t.Errorf("%d answers of %d", count.(*atomic.Int64).Load(), s)
			}
			return true
		})
	}
}

// Both nodes run every job at the same minute. A bill is written once a
// month, a turn is made once.
func TestJobsOnTwoNodesDoTheirWorkOnce(t *testing.T) {
	w := newWorld(t)
	n := w.start(w.url)
	h := w.home(n, 3)
	p := h.people[0]
	const rules = 8
	for i := range rules {
		splits := make([]map[string]any, len(h.people))
		for k, q := range h.people {
			splits[k] = map[string]any{"user_id": q.id}
		}
		p.must(n, "POST", "/recurring-expenses", map[string]any{
			"group_id": h.group, "payer_id": p.id, "amount": 1000 + i, "description": fmt.Sprintf("bill %d", i), "category": "bills",
			"currency": "EUR", "frequency": "weekly", "is_active": true, "next_due": time.Now().Add(time.Hour).UTC().Format(time.RFC3339),
			"split_mode": "equal", "split_inputs": splits,
		})
		p.must(n, "POST", "/chores", map[string]any{"group_id": h.group, "name": fmt.Sprintf("chore %d", i), "frequency": "daily"})
	}
	// Three weeks were missed.
	w.exec("UPDATE recurring_expenses SET next_due = now() - interval '15 days'")
	w.exec("UPDATE group_memberships SET joined_at = now() - interval '90 days', first_joined_at = now() - interval '90 days'")
	log := logger.New("test")
	var wg sync.WaitGroup
	for range 6 {
		wg.Go(func() { jobs.NewRecurringExpenseJobWithDispatcher(w.db, nil, log).Run() })
		wg.Go(func() { jobs.NewChoreScheduler(w.db, log).Run() })
		wg.Go(func() { jobs.NewGuestCleanup(w.db, log).Run() })
		wg.Go(func() { jobs.NewMemberStays(w.db, nil, log).Run() })
	}
	wg.Wait()
	require.EqualValues(t, rules*3, w.one("SELECT count(*) FROM expenses"))
	require.EqualValues(t, rules*3, w.one("SELECT count(*) FROM (SELECT DISTINCT description, date FROM expenses) x"))
	require.Zero(t, w.one("SELECT count(*) FROM (SELECT chore_id FROM chore_assignments WHERE status = 'pending' GROUP BY chore_id HAVING count(*) > 1) x"), "chores with two open turns")
	w.moneyAddsUp()
}

// People join, tick off the same chore and leave at the same moment, on two
// nodes.
func TestPeopleComeAndGoAtOnce(t *testing.T) {
	w := newWorld(t)
	nodes := []*node{w.start(w.url), w.start(w.url)}
	h := w.home(nodes[0], 2)
	first := h.people[0]
	var chores []string
	for i := range 6 {
		chores = append(chores, first.must(nodes[0], "POST", "/chores", map[string]any{"group_id": h.group, "name": fmt.Sprintf("c%d", i), "frequency": "daily"}).field("id"))
	}
	code := first.must(nodes[0], "POST", "/groups/"+h.group+"/members", map[string]any{"role": "member"}).field("code")
	newcomers := []*phone{w.phone(nodes[0]), w.phone(nodes[1]), w.phone(nodes[0])}
	everyone := append(append([]*phone{}, h.people...), newcomers...)

	for round := range 6 {
		var wg sync.WaitGroup
		for _, p := range newcomers {
			for _, n := range nodes { // a double tap, or two of their devices
				wg.Go(func() { p.do(n, "POST", "/groups/join", "", map[string]any{"code": code}) })
			}
		}
		wg.Wait()
		require.EqualValues(t, 5, w.one("SELECT count(*) FROM group_memberships WHERE group_id = $1 AND left_at IS NULL", h.group), "round %d", round)

		done := make([]atomic.Int32, len(chores))
		for i, chore := range chores {
			var turn string
			var list []struct {
				ID      string `json:"id"`
				ChoreID string `json:"chore_id"`
			}
			_ = json.Unmarshal(first.must(nodes[0], "GET", "/chores/current?group_id="+h.group, nil).body, &list)
			for _, a := range list {
				if a.ChoreID == chore {
					turn = a.ID
				}
			}
			for k, p := range everyone {
				wg.Go(func() {
					body := map[string]any{}
					if turn != "" {
						body["assignment_id"] = turn
					}
					if p.do(nodes[k%2], "POST", "/chores/"+chore+"/complete", "", body).status < 300 {
						done[i].Add(1)
					}
				})
			}
			for k, p := range newcomers {
				if i == k {
					wg.Go(func() { p.do(nodes[k%2], "DELETE", "/groups/"+h.group+"/members/"+p.id, "", nil) })
				}
			}
		}
		wg.Wait()
		require.Zero(t, w.one("SELECT count(*) FROM (SELECT assignment_id FROM chore_completions GROUP BY assignment_id HAVING count(*) > 1) x"), "turns done twice")
		require.Zero(t, w.one("SELECT count(*) FROM (SELECT chore_id FROM chore_assignments WHERE status = 'pending' GROUP BY chore_id HAVING count(*) > 1) x"), "chores with two open turns")
		require.Zero(t, w.one(`SELECT count(*) FROM chore_assignments a JOIN chores c ON c.id = a.chore_id
			WHERE a.status = 'pending' AND NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = c.group_id AND m.user_id = a.user_id AND m.left_at IS NULL)`), "open turns of someone who left (round %d)", round)
	}
	noServerErrors(t, everyone)
}
