package faults

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"slices"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// A node is killed (out of memory, power) while phones send changes, again
// and again. They try again on whichever node answers, and every change is
// saved once.
func TestAKilledNodeLosesNothing(t *testing.T) {
	w := newWorld(t)
	steady := w.start(w.url)
	var doomed atomic.Pointer[node]
	doomed.Store(w.start(w.url))
	h := w.home(steady, 3)

	stop := make(chan struct{})
	var helpers sync.WaitGroup
	helpers.Go(func() {
		for {
			select {
			case <-stop:
				return
			case <-time.After(700 * time.Millisecond):
				doomed.Load().kill()
				// A change cut short keeps its key for a minute; the test
				// does not wait that long.
				_, _ = w.db.Exec(context.Background(), "UPDATE request_idempotency SET created_at = now() - interval '6 minutes' WHERE state = 'processing' AND created_at < now() - interval '200 milliseconds'")
				doomed.Store(w.start(w.url))
			}
		}
	})
	helpers.Go(func() {
		for {
			select {
			case <-stop:
				return
			case <-time.After(300 * time.Millisecond):
				// Nothing takes 3 s here: what is still marked belongs to a killed node.
				_, _ = w.db.Exec(context.Background(), "UPDATE request_idempotency SET created_at = now() - interval '6 minutes' WHERE state = 'processing' AND created_at < now() - interval '3 seconds'")
			}
		}
	})

	const each = 60
	var wg sync.WaitGroup
	errs := make(chan error, 1000)
	for i, p := range h.people {
		for lane := range 3 {
			wg.Go(func() {
				for j := range each {
					nodes := func() *node {
						if rand.IntN(3) == 0 {
							return steady
						}
						return doomed.Load()
					}
					what := fmt.Sprintf("%d-%d-%d", i, lane, j)
					var err error
					switch lane {
					case 0:
						_, err = p.outbox(nodes, "POST", "/expenses", h.expense(p, 1000+j, what), 90*time.Second)
					case 1:
						_, err = p.outbox(nodes, "POST", "/lists/"+h.list+"/items", map[string]any{"name": what, "quantity": 1}, 90*time.Second)
					case 2:
						_, err = p.outbox(nodes, "POST", "/chores", map[string]any{"group_id": h.group, "name": what, "frequency": "weekly"}, 90*time.Second)
					}
					if err != nil {
						errs <- fmt.Errorf("%s: %w", what, err)
					}
				}
			})
		}
	}
	wg.Wait()
	close(stop)
	helpers.Wait()
	close(errs)
	for err := range errs {
		t.Error(err)
	}
	all := int64(each * len(h.people))
	assert.Equal(t, all, w.one("SELECT count(*) FROM expenses"), "expenses")
	assert.Equal(t, all, w.one("SELECT count(*) FROM list_items"), "list items")
	assert.Equal(t, all, w.one("SELECT count(*) FROM chores"), "chores")
	assert.Zero(t, w.one("SELECT count(*) FROM chores c WHERE NOT EXISTS (SELECT 1 FROM chore_assignments a WHERE a.chore_id = c.id)"), "chores nobody can tick off")
	w.moneyAddsUp()
}

// Everyone adds, edits, deletes and settles at the same moment on two nodes.
// The books still add up, every payment is answered once, and nobody gets
// an error for it.
func TestMoneyAddsUpAcrossNodes(t *testing.T) {
	w := newWorld(t)
	nodes := []*node{w.start(w.url), w.start(w.url)}
	h := w.home(nodes[0], 5)
	any2 := func() *node { return nodes[rand.IntN(2)] }

	var ids []string
	for i := range 12 {
		ids = append(ids, h.people[0].must(nodes[0], "POST", "/expenses", h.expense(h.people[i%5], 1001+i*7, "seed")).field("id"))
	}
	var wg sync.WaitGroup
	for i, p := range h.people {
		for range 3 {
			wg.Go(func() {
				for j := range 40 {
					id := ids[rand.IntN(len(ids))]
					switch rand.IntN(6) {
					case 0:
						p.do(any2(), "POST", "/expenses", "", h.expense(p, 100+rand.IntN(9999), "new"))
					case 1:
						p.do(any2(), "PATCH", "/expenses/"+id, "", map[string]any{"amount": 100 + rand.IntN(9999)})
					case 2:
						e := h.expense(p, 100+rand.IntN(9999), "")
						p.do(any2(), "PATCH", "/expenses/"+id, "", map[string]any{"amount": e["amount"], "split_mode": "equal", "splits": e["splits"].([]map[string]any)[:1+rand.IntN(5)]})
					case 3:
						if j%8 == 0 {
							p.do(any2(), "DELETE", "/expenses/"+id, "", nil)
						}
					default:
						to := h.people[(i+1+rand.IntN(4))%5]
						s := p.do(any2(), "POST", "/finance/settlements", "", map[string]any{"group_id": h.group, "from_user_id": p.id, "to_user_id": to.id, "amount": 1 + rand.IntN(5000)})
						if sid := s.field("id"); s.status == 201 {
							var both sync.WaitGroup
							var yes atomic.Int32
							for k, verb := range []string{"confirm", "decline", "confirm"} {
								both.Go(func() {
									if to.do(nodes[k%2], "POST", "/finance/settlements/"+sid+"/"+verb, "", nil).status < 300 {
										yes.Add(1)
									}
								})
							}
							both.Wait()
							if yes.Load() == 0 {
								t.Error("a payment nobody could answer")
							}
						}
					}
				}
			})
		}
	}
	wg.Wait()
	for _, p := range h.people {
		p.seen.Range(func(status, count any) bool {
			if s := status.(int); s == 0 || s >= 500 {
				t.Errorf("%d answers of %d", count.(*atomic.Int64).Load(), s)
			}
			return true
		})
	}
	w.moneyAddsUp()

	// What the app shows is what the rows say.
	want := map[string]int64{}
	rows, err := w.db.Query(context.Background(), `
		SELECT u, SUM(n)::bigint FROM (
			SELECT payer_id AS u, base_amount AS n FROM expenses
			UNION ALL SELECT user_id, -amount FROM splits
			UNION ALL SELECT from_user_id, amount FROM settlements WHERE status = 'confirmed'
			UNION ALL SELECT to_user_id, -amount FROM settlements WHERE status = 'confirmed') x GROUP BY u`)
	require.NoError(t, err)
	for rows.Next() {
		var id [16]byte
		var n int64
		require.NoError(t, rows.Scan(&id, &n))
		want[fmt.Sprintf("%x-%x-%x-%x-%x", id[:4], id[4:6], id[6:8], id[8:10], id[10:])] = n
	}
	require.NoError(t, rows.Err())
	var sum int64
	for _, n := range want {
		sum += n
	}
	require.Zero(t, sum, "the household's balances sum to zero")
	for _, n := range nodes {
		var got struct {
			Balances []struct {
				UserID string `json:"user_id"`
				Total  int64  `json:"total"`
			} `json:"balances"`
		}
		body := h.people[0].must(n, "GET", "/finance/summary?group_id="+h.group, nil).body
		require.NoError(t, json.Unmarshal(body, &got))
		require.NotEmpty(t, got.Balances, "%s", body)
		for _, b := range got.Balances {
			require.Equal(t, want[b.UserID], b.Total, "balance of %s", b.UserID)
		}
	}
}

// Every change reaches every open app on both nodes, once, through a cut
// of one node's database and a restart of the other.
func TestEveryStreamHearsEveryEventOnce(t *testing.T) {
	w := newWorld(t)
	line := w.wire()
	a, b := w.start(line.url(w)), w.start(w.url)
	h := w.home(b, 4)

	type app struct {
		p     *phone
		on    *node
		parts []*stream
	}
	apps := make([]*app, 0, 8)
	for i := range 8 {
		on := a
		if i%2 == 1 {
			on = b
		}
		apps = append(apps, &app{p: h.people[i/2], on: on})
	}
	for _, x := range apps {
		x.parts = append(x.parts, x.p.listen(x.on, h.group, ""))
	}
	from := w.one("SELECT COALESCE(max(id), 0) FROM sse_events")

	var restarted atomic.Pointer[node]
	restarted.Store(b)
	var wg sync.WaitGroup
	for i, p := range h.people {
		wg.Go(func() {
			for j := range 60 {
				_, err := p.outbox(func() *node {
					if (i+j)%2 == 0 {
						return a
					}
					return restarted.Load()
				}, "POST", "/lists/"+h.list+"/items", map[string]any{"name": fmt.Sprintf("%d-%d", i, j)}, 60*time.Second)
				if err != nil {
					t.Error(err)
				}
				time.Sleep(20 * time.Millisecond)
			}
		})
	}
	time.Sleep(400 * time.Millisecond)
	line.cut()
	time.Sleep(400 * time.Millisecond)
	b.term(40 * time.Second)
	again := w.start(w.url)
	restarted.Store(again)
	for _, x := range apps {
		if x.on == b {
			<-x.parts[0].ended
			x.on = again
			x.parts = append(x.parts, x.p.listen(again, h.group, x.parts[0].last()))
		}
	}
	wg.Wait()

	rows, err := w.db.Query(context.Background(), "SELECT id::text FROM sse_events WHERE group_id = $1 AND id > $2 AND event_type LIKE 'list:item%'", h.group, from)
	require.NoError(t, err)
	var want []string
	for rows.Next() {
		var id string
		require.NoError(t, rows.Scan(&id))
		want = append(want, id)
	}
	require.NoError(t, rows.Err())
	require.GreaterOrEqual(t, len(want), 240)
	for i, x := range apps {
		heard := func() map[string]int {
			m := map[string]int{}
			for _, s := range x.parts {
				for _, id := range s.got() {
					m[id]++
				}
			}
			return m
		}
		// A node whose database connection broke while it stored an event
		// tells its own streams without the id the row did get.
		missing := func() (n int) {
			for _, s := range x.parts {
				n -= s.unnumbered()
			}
			m := heard()
			for _, id := range want {
				if m[id] == 0 {
					n++
				}
			}
			return n
		}
		deadline := time.Now().Add(15 * time.Second)
		for missing() > 0 && time.Now().Before(deadline) {
			time.Sleep(50 * time.Millisecond)
		}
		if n := missing(); n > 0 {
			t.Errorf("app %d never heard %d of %d events", i, n, len(want))
		}
		// Across a reconnect the replay may repeat one: two nodes' events do
		// not arrive in the order of their ids. On one connection never.
		for _, s := range x.parts {
			got := s.got()
			if twice := len(got) - len(slices.Compact(slices.Sorted(slices.Values(got)))); twice > 0 {
				t.Errorf("app %d heard %d events twice on one connection", i, twice)
			}
			s.cancel()
		}
	}
}

// A deploy starts every node at once on a database that has pending
// migrations, and one of them dies half-way.
func TestNodesMigrateTogether(t *testing.T) {
	w := newWorld(t)
	env := []string{"RUN_MIGRATIONS_ON_STARTUP=true"}
	first := w.launch(w.url, env...)
	eventually(t, 30*time.Second, "migrating", func() bool {
		var n int64
		err := w.db.QueryRow(context.Background(), "SELECT version FROM schema_migrations").Scan(&n)
		return err == nil && n > 20
	})
	others := []*node{w.launch(w.url, env...), w.launch(w.url, env...)}
	time.Sleep(100 * time.Millisecond)
	first.kill()
	for _, n := range others {
		n.waitReady(4 * time.Minute)
	}
	require.EqualValues(t, 0, w.one("SELECT count(*) FROM schema_migrations WHERE dirty"))
	require.EqualValues(t, 0, w.one("SELECT count(*) FROM pg_index WHERE NOT indisvalid"))
	w.home(others[0], 2)
}

// A deploy stops a node while phones are sending and streams are open. What
// it took on it answers, and it is gone well before Docker loses patience.
func TestStoppingANodeDropsNoAnswer(t *testing.T) {
	w := newWorld(t)
	n := w.start(w.url)
	h := w.home(n, 2)
	streams := []*stream{h.people[0].listen(n, h.group, ""), h.people[1].listen(n, h.group, "")}

	var stopping atomic.Bool
	var saved atomic.Int64
	var wg sync.WaitGroup
	for i, p := range h.people {
		for lane := range 4 {
			wg.Go(func() {
				for j := range 10_000 {
					a := p.do(n, "POST", "/lists/"+h.list+"/items", fmt.Sprintf("stop-%d-%d-%d", i, lane, j), map[string]any{"name": fmt.Sprintf("%d-%d-%d", i, lane, j)})
					if a.status == 201 {
						saved.Add(1)
						continue
					}
					if a.status != 0 || !stopping.Load() {
						t.Errorf("answered %d %s %v", a.status, a.body, a.err)
					}
					return
				}
			})
		}
	}
	// Long enough for changes to be on their way, too short for anybody to
	// reach what the server takes from one address a minute (600 requests).
	time.Sleep(250 * time.Millisecond)
	stopping.Store(true)
	took := n.term(20 * time.Second)
	wg.Wait()
	for _, s := range streams {
		<-s.ended
	}
	t.Logf("stopped in %s after %d changes", took.Round(time.Millisecond), saved.Load())
	require.Equal(t, saved.Load(), w.one("SELECT count(*) FROM list_items"), "changes saved whose answer never came")
}

// Streams open and close all day; nothing of them may stay.
func TestStreamsLeaveNothingBehind(t *testing.T) {
	w := newWorld(t)
	n := w.start(w.url)
	h := w.home(n, 8)
	time.Sleep(time.Second)
	before := n.goroutines()
	for range 5 {
		var open []*stream
		for i := range 60 {
			s := h.people[i%8].listen(n, h.group, "")
			require.Equal(t, 200, s.status, "stream %d", i)
			open = append(open, s)
		}
		for _, s := range open {
			s.cancel()
			<-s.ended
		}
	}
	eventually(t, 20*time.Second, "the streams' goroutines ended", func() bool { return n.goroutines() <= before+5 })
	require.LessOrEqual(t, w.one("SELECT count(*) FROM pg_stat_activity WHERE datname = current_database()"), int64(30))
	t.Logf("goroutines %d before, %d after", before, n.goroutines())
}
