package faults

import (
	"context"
	"fmt"
	"net/url"
	"os"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The database moves to the other machine under load, as pg_auto_failover
// does it: the primary is gone, its standby takes over some seconds later.
// Every change is saved once, nobody is signed out or told anything worse
// than "try again", and every open app hears of everything.
//
// MITLIST_STANDBY_URL is a synchronous standby of TEST_DATABASE_URL's
// Postgres. It is promoted, so the pair has to be made anew for each run
// (scripts/rehearsal does).
func TestDatabaseMovesToTheOtherMachine(t *testing.T) {
	standby := os.Getenv("MITLIST_STANDBY_URL")
	if standby == "" {
		t.Skip("set MITLIST_STANDBY_URL to rehearse a failover")
	}
	w := newWorld(t)
	there, err := url.Parse(standby)
	require.NoError(t, err)
	there.Path = "/" + w.name
	far := &world{t: t, url: there.String(), name: w.name}

	// Without its standby the first Postgres would wait for it at every commit,
	// the one that drops the test's database included.
	t.Cleanup(func() { w.exec("ALTER SYSTEM RESET synchronous_standby_names"); w.exec("SELECT pg_reload_conf()") })

	near, over := w.wire(), far.wire()
	both, err := url.Parse(w.url)
	require.NoError(t, err)
	both.Host = near.ln.Addr().String() + "," + over.ln.Addr().String()
	both.RawQuery = "target_session_attrs=read-write&connect_timeout=3&sslmode=disable"

	f := &fleet{}
	f.nodes[0].Store(w.start(both.String(), migrates))
	f.nodes[1].Store(w.start(both.String(), keepsDB))
	h := w.home(f.any(), 4)
	saved := &tally{}
	stop, quiet := make(chan struct{}), make(chan struct{})
	var wg, ears sync.WaitGroup
	var listeners []*listener
	for _, p := range h.people {
		l := &listener{p: p, group: h.group, heard: map[string]int{}, turned: map[int]int{}}
		listeners = append(listeners, l)
		ears.Go(func() { l.run(f, quiet) })
	}
	time.Sleep(time.Second)
	from := w.one("SELECT COALESCE(max(id), 0) FROM sse_events")
	h.live(t, f, stop, &wg, saved)
	time.Sleep(4 * time.Second)

	near.down()
	gone := time.Now()
	time.Sleep(5 * time.Second)
	pool, err := pgxpool.New(context.Background(), far.url)
	require.NoError(t, err)
	defer pool.Close()
	far.db = pool
	far.exec("SELECT pg_promote()")
	before := saved.items.Load()
	eventually(t, 60*time.Second, "changes saved on the other machine", func() bool { return saved.items.Load() > before+20 })
	t.Logf("saving again %s after the primary went, 5s of them without any primary", time.Since(gone).Round(100*time.Millisecond))
	time.Sleep(5 * time.Second)
	close(stop)
	wg.Wait()

	assert.Equal(t, saved.items.Load(), far.one("SELECT count(*) FROM list_items"), "list items")
	assert.Equal(t, saved.expenses.Load(), far.one("SELECT count(*) FROM expenses"), "expenses")
	assert.Equal(t, saved.meals.Load(), far.one("SELECT count(*) FROM meal_plans"), "meals")
	assert.Equal(t, saved.notes.Load(), far.one("SELECT count(*) FROM pinwall_posts"), "notes")
	assert.Equal(t, saved.chores.Load(), far.one("SELECT count(*) FROM chores"), "chores")
	assert.Equal(t, saved.done.Load(), far.one("SELECT count(*) FROM chore_completions"), "chores done")
	far.moneyAddsUp()
	time.Sleep(10 * time.Second)
	close(quiet)
	ears.Wait()
	rows, err := far.db.Query(context.Background(), "SELECT id::text FROM sse_events WHERE group_id = $1 AND id > $2", h.group, from)
	require.NoError(t, err)
	var want []string
	for rows.Next() {
		var id string
		require.NoError(t, rows.Scan(&id))
		want = append(want, id)
	}
	for i, l := range listeners {
		missed := 0
		for _, id := range want {
			if l.heard[id] == 0 {
				missed++
			}
		}
		if missed > l.bare {
			t.Errorf("app %d never heard %d of %d changes (%d came without an id), turned away %v", i, missed, len(want), l.bare, l.turned)
		}
	}
	statuses := map[string]int64{}
	for _, p := range h.people {
		p.seen.Range(func(status, count any) bool {
			n := count.(*atomic.Int64).Load()
			statuses[fmt.Sprint(status)] += n
			if s := status.(int); s == 0 || s >= 500 && s != 503 {
				t.Errorf("%d answers of %d", n, s)
			}
			return true
		})
	}
	t.Logf("answers: %v; saved %d items, %d expenses; %d refreshes", statuses, saved.items.Load(), saved.expenses.Load(), saved.refreshes.Load())
}
