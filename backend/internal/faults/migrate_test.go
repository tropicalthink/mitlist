package faults

import (
	"context"
	_ "embed"
	"fmt"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"
)

//go:embed testdata/years.sql
var years string

// people is how many accounts the grown database gets (REHEARSAL_PEOPLE);
// each brings about 40 list items, 32 meals and 20 shares of an expense.
func people() int {
	if n, err := strconv.Atoi(os.Getenv("REHEARSAL_PEOPLE")); err == nil {
		return n
	}
	return 4000
}

func (w *world) grow() {
	w.t.Helper()
	conn, err := pgx.Connect(context.Background(), w.url)
	require.NoError(w.t, err)
	defer conn.Close(context.Background())
	start := time.Now()
	_, err = conn.PgConn().Exec(context.Background(), strings.ReplaceAll(years, ":people", strconv.Itoa(people()))).ReadAll()
	require.NoError(w.t, err)
	w.t.Logf("grown in %s: %d people, %d households, %d list items, %d expenses, %d meals", time.Since(start).Round(time.Second),
		w.one("SELECT count(*) FROM users"), w.one("SELECT count(*) FROM groups"), w.one("SELECT count(*) FROM list_items"),
		w.one("SELECT count(*) FROM expenses"), w.one("SELECT count(*) FROM meal_plans"))
}

// The new version migrates a large, old database while the live one goes on
// serving, and while something reads a table for a long time (the nightly
// pg_dump holds every table so). Nobody waits longer than a page may take to
// load, nobody gets an error, and the new node comes up.
func TestMigratingUnderLoad(t *testing.T) {
	w := newWorld(t)
	old := w.startOld(w.url, migrates)
	w.grow()
	h := w.home(old, 3)
	dinner := h.people[0].must(old, "POST", "/meal-plans", map[string]any{"group_id": h.group, "date": "2030-01-01", "slot": "dinner", "kind": "out", "note": "x"}).field("id")
	was := w.one("SELECT version FROM schema_migrations")

	// The backup: a transaction that has read every table and stays open.
	ctx := context.Background()
	dump, err := pgx.Connect(ctx, w.url)
	require.NoError(t, err)
	defer dump.Close(ctx)
	reading, err := dump.Begin(ctx)
	require.NoError(t, err)
	// Every table, whatever this release changes; without schema_migrations,
	// as the migration would wait for that one first and touch no other.
	var tables string
	require.NoError(t, reading.QueryRow(ctx, `SELECT string_agg(format('%I', tablename), ', ') FROM pg_tables
		WHERE schemaname = 'public' AND tablename <> 'schema_migrations'`).Scan(&tables))
	_, err = reading.Exec(ctx, "LOCK TABLE "+tables+" IN ACCESS SHARE MODE")
	require.NoError(t, err)

	stop := make(chan struct{})
	var wg sync.WaitGroup
	var asked atomic.Int64
	var slowest atomic.Int64
	use := func(p *phone, what string, step func(i int) answer) {
		p.roams = true
		wg.Go(func() {
			for i := 0; ; i++ {
				select {
				case <-stop:
					return
				case <-time.After(150 * time.Millisecond): // within one person's limit
				}
				start := time.Now()
				a := step(i)
				took := time.Since(start)
				asked.Add(1)
				for max := slowest.Load(); int64(took) > max && !slowest.CompareAndSwap(max, int64(took)); max = slowest.Load() {
				}
				if a.status >= 400 || a.status == 0 {
					t.Errorf("%s while migrating: %d %s %v after %s", what, a.status, a.body, a.err, took)
				}
			}
		})
	}
	month := "/meal-plans?group_id=" + h.group + "&from=2029-12-20&to=2030-01-20"
	for _, p := range h.people {
		use(p, "reading the meals", func(int) answer { return p.do(old, "GET", month, "", nil) })
		use(p, "changing a meal", func(i int) answer {
			return p.do(old, "PATCH", "/meal-plans/"+dinner, "", map[string]any{"servings": 1 + i%5})
		})
		use(p, "opening the app", func(int) answer { return p.do(old, "GET", "/auth/me", "", nil) })
		use(p, "naming oneself", func(i int) answer {
			return p.do(old, "PATCH", "/auth/me", "", map[string]any{"first_name": fmt.Sprintf("N%d", i)})
		})
	}
	time.Sleep(2 * time.Second)
	t.Logf("before: %d requests, the slowest %s", asked.Load(), time.Duration(slowest.Swap(0)).Round(time.Millisecond))

	started := time.Now()
	fresh := w.launch(w.url, migrates)
	time.Sleep(20 * time.Second)
	during := time.Duration(slowest.Load())
	require.Equal(t, was, w.one("SELECT version FROM schema_migrations WHERE NOT dirty UNION ALL SELECT $1 LIMIT 1", was), "it cannot have migrated yet")
	require.NoError(t, reading.Rollback(ctx))
	fresh.waitReady(90 * time.Second)
	t.Logf("migrated and serving %s after the start, %s after the long read ended", time.Since(started).Round(time.Millisecond), (time.Since(started) - 20*time.Second).Round(time.Millisecond))
	for _, line := range strings.Split(fresh.log.String(), "\n") {
		if strings.Contains(line, "migrat") && !strings.Contains(line, "configuration loaded") {
			t.Log(line)
		}
	}
	time.Sleep(time.Second)
	close(stop)
	wg.Wait()
	t.Logf("%d requests; the slowest %s during the long read, %s in all", asked.Load(), during.Round(time.Millisecond), time.Duration(slowest.Load()).Round(time.Millisecond))
	require.Greater(t, w.one("SELECT version FROM schema_migrations WHERE NOT dirty"), was)
	require.Less(t, time.Duration(slowest.Load()), 8*time.Second, "people waited for the migration")
	h.people[0].must(fresh, "GET", month, nil)
}
