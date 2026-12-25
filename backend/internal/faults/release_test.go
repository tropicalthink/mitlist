package faults

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The tests in this file run the version that is live beside this one, on
// one database, as a release does for some minutes. They need
//
//	MITLIST_OLD_API_BIN     the live version's API binary
//	MITLIST_OLD_MIGRATIONS  its migrations directory
//
// (scripts/rehearsal takes both out of the live image).

// launchOld starts a node of the live version.
func (w *world) launchOld(dbURL string, env ...string) *node {
	w.t.Helper()
	bin, migrations := os.Getenv("MITLIST_OLD_API_BIN"), os.Getenv("MITLIST_OLD_MIGRATIONS")
	if bin == "" || migrations == "" {
		w.t.Skip("set MITLIST_OLD_API_BIN and MITLIST_OLD_MIGRATIONS to rehearse a release")
	}
	return w.launchBinary(bin, dbURL, append([]string{"MIGRATIONS_PATH=" + migrations}, env...)...)
}

func (w *world) startOld(dbURL string, env ...string) *node {
	w.t.Helper()
	n := w.launchOld(dbURL, env...)
	n.old = true
	n.waitReady(4 * time.Minute)
	return n
}

const (
	migrates = "RUN_MIGRATIONS_ON_STARTUP=true"
	keepsDB  = "RUN_MIGRATIONS_ON_STARTUP=false" // as production runs
)

// fleet is the nodes behind the tunnel. A node that is out for its update
// gets no requests, but one that has just been taken out may still be asked.
type fleet struct{ nodes [2]atomic.Pointer[node] }

func (f *fleet) any() *node {
	i := rand.IntN(2)
	if n := f.nodes[i].Load(); n != nil {
		return n
	}
	if n := f.nodes[1-i].Load(); n != nil {
		return n
	}
	return nil
}

// pace stretches the time between two things a phone does: 1 is far more
// than the live service sees, and more than a loaded machine relays in time.
const pace = 4

// tally counts what a household's phones were told is saved.
type tally struct{ items, expenses, meals, notes, chores, done, refreshes atomic.Int64 }

// live is a household whose phones all do something, all the time, on
// whichever node answers.
func (h *home) live(t *testing.T, f *fleet, stop <-chan struct{}, wg *sync.WaitGroup, saved *tally) {
	send := func(p *phone, method, path string, body any) (answer, bool) {
		a, err := p.outbox(f.any, method, path, body, 2*time.Minute)
		if err != nil {
			t.Errorf("%s %s: %v", method, path, err)
		}
		return a, err == nil
	}
	lane := func(every time.Duration, step func(i int)) {
		every *= pace
		wg.Go(func() {
			for i := 0; ; i++ {
				select {
				case <-stop:
					return
				case <-time.After(every/2 + rand.N(every)):
					step(i)
				}
			}
		})
	}
	for who, p := range h.people {
		p.roams = true
		lane(60*time.Millisecond, func(i int) {
			if _, ok := send(p, "POST", "/lists/"+h.list+"/items", map[string]any{"name": fmt.Sprintf("one %d-%d", who, i)}); ok {
				saved.items.Add(1)
			}
		})
		// What a visit to a list left in the outbox, in one request.
		lane(300*time.Millisecond, func(i int) {
			ops := make([]map[string]any, 5)
			for k := range ops {
				ops[k] = map[string]any{
					"method": "POST", "path": "/lists/" + h.list + "/items", "idempotency_key": uuid.NewString(),
					"body": map[string]any{"name": fmt.Sprintf("many %d-%d-%d", who, i, k)},
				}
			}
			for deadline := time.Now().Add(2 * time.Minute); len(ops) > 0; {
				a := p.do(f.any(), "POST", "/lists/ops", "", map[string]any{"ops": ops})
				var got struct {
					Results []struct {
						Status int
						Body   json.RawMessage
					}
				}
				_ = json.Unmarshal(a.body, &got)
				if v := judge(a); v == refused {
					t.Errorf("a batch refused: %d %s", a.status, a.body)
					return
				}
				for _, r := range got.Results {
					if r.Status >= 500 || r.Status == 409 || r.Status == 429 {
						break
					}
					if r.Status >= 300 {
						t.Errorf("an op of a batch refused: %d %s", r.Status, r.Body)
					} else {
						saved.items.Add(1)
					}
					ops = ops[1:]
				}
				if time.Now().After(deadline) {
					t.Errorf("a batch not saved within two minutes: %d %s %v", a.status, a.body, a.err)
					return
				}
				if len(ops) > 0 {
					time.Sleep(200 * time.Millisecond)
				}
			}
		})
		lane(150*time.Millisecond, func(i int) {
			if _, ok := send(p, "POST", "/expenses", h.expense(p, 100+i, fmt.Sprintf("bill %d-%d", who, i))); ok {
				saved.expenses.Add(1)
			}
		})
		lane(250*time.Millisecond, func(i int) {
			day := time.Now().AddDate(0, 0, who*200+i).Format(time.DateOnly) // one dinner a day
			if _, ok := send(p, "POST", "/meal-plans", map[string]any{"group_id": h.group, "date": day, "slot": "dinner", "kind": "out", "note": fmt.Sprintf("%d-%d", who, i)}); ok {
				saved.meals.Add(1)
			}
		})
		lane(250*time.Millisecond, func(i int) {
			if _, ok := send(p, "POST", "/pinwall/posts", map[string]any{"group_id": h.group, "content": fmt.Sprintf("note %d-%d", who, i)}); ok {
				saved.notes.Add(1)
			}
		})
		lane(400*time.Millisecond, func(i int) {
			a, ok := send(p, "POST", "/chores", map[string]any{"group_id": h.group, "name": fmt.Sprintf("chore %d-%d", who, i), "frequency": "weekly"})
			if !ok {
				return
			}
			saved.chores.Add(1)
			if _, ok := send(p, "POST", "/chores/"+a.field("id")+"/complete", map[string]any{}); ok {
				saved.done.Add(1)
			}
		})
		// The session goes on: each refresh lands on whichever node answers,
		// and one answer in three is lost, so the phone asks again with the
		// token it still has.
		lane(500*time.Millisecond, func(i int) {
			for deadline := time.Now().Add(time.Minute); ; time.Sleep(100 * time.Millisecond) {
				a := p.do(f.any(), "POST", "/auth/token/refresh", "", map[string]any{"refresh_token": p.refresh})
				if a.status == 401 || a.status == 403 {
					t.Errorf("signed out: %d %s", a.status, a.body)
					return
				}
				if a.status == 200 {
					if i%3 == 0 && !time.Now().After(deadline) {
						i++
						continue
					}
					p.refresh = a.field("refresh_token")
					check := &phone{t: t, id: p.id, token: a.field("access_token"), roams: true}
					if me := check.do(f.any(), "GET", "/auth/me", "", nil); me.status == 401 {
						t.Errorf("a fresh session refused by the other node: %s", me.body)
					}
					saved.refreshes.Add(1)
					return
				}
				if time.Now().After(deadline) {
					t.Errorf("no refresh within a minute: %d %s", a.status, a.body)
					return
				}
			}
		})
	}
}

// listener is one open app: it reconnects with its cursor to whichever node
// answers when its stream ends, as the app does.
type listener struct {
	p     *phone
	group string
	mu    sync.Mutex
	heard map[string]int
	twice int // on one connection
	bare  int
	// turned is how often a node would not open the stream, by answer.
	turned  map[int]int
	streams []span
}

// span is one connection: the ids it was to bring, and which version served it.
type span struct {
	after, last string
	heard       int
	old         bool
}

// of reports whether bringing id was this connection's to do.
func (s span) of(id string) bool {
	n, after, last := atoi(id), atoi(s.after), atoi(s.last)
	return n > after && n <= last
}

func atoi(id string) int64 {
	n, _ := strconv.ParseInt(id, 10, 64)
	return n
}

func (l *listener) run(f *fleet, stop <-chan struct{}) {
	cursor := ""
	for {
		n := f.any()
		s, status := l.p.tryListen(n, l.group, cursor)
		if s == nil {
			l.mu.Lock()
			l.turned[status]++
			l.mu.Unlock()
			select {
			case <-stop:
				return
			case <-time.After(100 * time.Millisecond):
				continue
			}
		}
		over := false
		select {
		case <-stop:
			over = true
			s.cancel()
			<-s.ended
		case <-s.ended:
		}
		l.mu.Lock()
		once := map[string]bool{}
		for _, id := range s.got() {
			l.heard[id]++
			if once[id] {
				l.twice++
			}
			once[id] = true
		}
		l.streams = append(l.streams, span{after: cursor, last: s.last(), heard: len(once), old: n.old})
		l.bare += s.unnumbered()
		l.mu.Unlock()
		if last := s.last(); last != "" {
			cursor = last
		}
		if over {
			return
		}
	}
}

// swap takes node i out, stops it and puts what next starts in its place.
func (f *fleet) swap(t *testing.T, i int, next func() *node) {
	t.Helper()
	was := f.nodes[i].Swap(nil)
	took := was.term(40 * time.Second)
	start := time.Now()
	f.nodes[i].Store(next())
	t.Logf("node %d: stopped in %s, its successor served after %s", i, took.Round(time.Millisecond), time.Since(start).Round(time.Millisecond))
}

// A release: this version replaces the live one node by node while every
// phone goes on, and is then taken back the same way, the database staying as
// it is. Nothing is lost, doubled or refused, every open app hears of every
// change, and nobody is signed out. A change the live version keeps from the
// apps on its own streams is told, not failed: that is out already, and this
// release cannot change it.
func TestReleaseAndWayBack(t *testing.T) {
	w := newWorld(t)
	f := &fleet{}
	f.nodes[0].Store(w.startOld(w.url, migrates))
	f.nodes[1].Store(w.startOld(w.url, keepsDB))
	was := w.one("SELECT version FROM schema_migrations")

	saved := &tally{}
	stop := make(chan struct{})
	quiet := make(chan struct{})
	var wg, ears sync.WaitGroup
	var homes []*home
	var listeners []*listener
	for range 3 {
		h := w.home(f.any(), 3)
		homes = append(homes, h)
		for _, p := range h.people {
			l := &listener{p: p, group: h.group, heard: map[string]int{}, turned: map[int]int{}}
			listeners = append(listeners, l)
			ears.Go(func() { l.run(f, quiet) })
		}
	}
	time.Sleep(500 * time.Millisecond)
	from := w.one("SELECT COALESCE(max(id), 0) FROM sse_events")
	for _, h := range homes {
		h.live(t, f, stop, &wg, saved)
	}
	mixed := 6 * time.Second
	time.Sleep(mixed / 2)
	f.swap(t, 0, func() *node { return w.start(w.url, migrates) })
	require.Greater(t, w.one("SELECT version FROM schema_migrations"), was-1)
	time.Sleep(mixed)
	f.swap(t, 1, func() *node { return w.start(w.url, keepsDB) })
	time.Sleep(mixed / 2)
	forward := saved.items.Load() + saved.expenses.Load()
	f.swap(t, 0, func() *node { return w.startOld(w.url, keepsDB) })
	time.Sleep(mixed)
	f.swap(t, 1, func() *node { return w.startOld(w.url, keepsDB) })
	time.Sleep(mixed / 2)
	close(stop)
	wg.Wait()
	require.Greater(t, saved.items.Load()+saved.expenses.Load(), forward, "nothing was saved on the way back")

	assert.Equal(t, saved.items.Load(), w.one("SELECT count(*) FROM list_items"), "list items")
	assert.Zero(t, w.one("SELECT count(*) FROM (SELECT 1 FROM list_items GROUP BY list_id, name HAVING count(*) > 1) x"), "doubled items")
	assert.Equal(t, saved.expenses.Load(), w.one("SELECT count(*) FROM expenses"), "expenses")
	assert.Equal(t, saved.meals.Load(), w.one("SELECT count(*) FROM meal_plans"), "meals")
	assert.Equal(t, saved.notes.Load(), w.one("SELECT count(*) FROM pinwall_posts"), "notes")
	assert.Equal(t, saved.chores.Load(), w.one("SELECT count(*) FROM chores"), "chores")
	assert.Equal(t, saved.done.Load(), w.one("SELECT count(*) FROM chore_completions"), "chores done")
	w.moneyAddsUp()

	rows, err := w.db.Query(context.Background(), "SELECT id::text, group_id::text, event_type FROM sse_events WHERE id > $1", from)
	require.NoError(t, err)
	want, kind := map[string][]string{}, map[string]string{}
	for rows.Next() {
		var id, group, eventType string
		require.NoError(t, rows.Scan(&id, &group, &eventType))
		kind[id] = eventType
		want[group] = append(want[group], id)
	}
	require.NoError(t, rows.Err())
	time.Sleep(5 * time.Second)
	close(quiet)
	ears.Wait()
	for i, l := range listeners {
		missed, first, kinds, live := 0, "", map[string]int{}, 0
		for _, id := range want[l.group] {
			if l.heard[id] == 0 {
				if slices.ContainsFunc(l.streams, func(s span) bool { return s.old && s.of(id) }) {
					live++
					continue
				}
				if missed++; first == "" {
					first = id
				}
				kinds[kind[id]]++
			}
		}
		if missed > l.bare {
			t.Errorf("app %d never heard %d of %d changes (%d came without an id): %v", i, missed, len(want[l.group]), l.bare, kinds)
			t.Logf("app %d: turned away %v, streams %v, missed first %s", i, l.turned, l.streams, first)
		}
		if live > 0 {
			t.Logf("app %d: the live version's own streams left out %d of %d", i, live, len(want[l.group]))
		}
		assert.Zero(t, l.twice, "app %d heard changes twice on one connection", i)
	}
	t.Logf("saved: %d items, %d expenses, %d meals, %d notes, %d chores, %d done; %d refreshes",
		saved.items.Load(), saved.expenses.Load(), saved.meals.Load(), saved.notes.Load(), saved.chores.Load(), saved.done.Load(), saved.refreshes.Load())
	for _, h := range homes {
		for _, p := range h.people {
			p.seen.Range(func(status, count any) bool {
				if s := status.(int); s >= 500 && s != 502 && s != 503 && s != 504 {
					t.Errorf("%d answers of %d", count.(*atomic.Int64).Load(), s)
				}
				return true
			})
		}
	}
}

// The way back in detail. The version before runs on the migrated database as
// long as it does not try to migrate; asked to, it refuses to start, as it does
// not know the newest migration. The down migration can be run while it serves,
// and the new version then starts from there again.
func TestOldVersionOnTheMigratedDatabase(t *testing.T) {
	w := newWorld(t)
	w.startOld(w.url, migrates).kill()
	was := w.one("SELECT version FROM schema_migrations")
	fresh := w.start(w.url, migrates)
	now := w.one("SELECT version FROM schema_migrations")
	h := w.home(fresh, 2)
	p := h.people[0]
	meal := func(n *node, day string) string {
		return p.must(n, "POST", "/meal-plans", map[string]any{"group_id": h.group, "date": day, "slot": "dinner", "kind": "out", "note": day}).field("id")
	}
	meal(fresh, "2030-01-01")
	fresh.term(40 * time.Second)

	old := w.startOld(w.url, keepsDB)
	month := "/meal-plans?include=entries&group_id=" + h.group + "&from=2029-12-20&to=2030-01-20"
	require.Contains(t, string(p.must(old, "GET", month, nil).body), "2030-01-01")
	meal(old, "2030-01-02")
	p.must(old, "GET", "/groups/"+h.group+"/home?date=2030-01-01", nil)

	if now == was {
		t.Log("nothing to migrate between the two versions")
		return
	}
	stuck := w.launchOld(w.url, migrates)
	eventually(t, 60*time.Second, "the old version said it cannot migrate", func() bool {
		said := stuck.log.String()
		return strings.Contains(said, "failed to run startup migrations") || strings.Contains(said, "not updating the database")
	})
	stuck.kill()

	files, err := filepath.Glob("../../migrations/*.down.sql")
	require.NoError(t, err)
	for v := now; v > was; v-- {
		for _, name := range files {
			if strings.HasPrefix(filepath.Base(name), fmt.Sprintf("%06d_", v)) {
				sql, err := os.ReadFile(name)
				require.NoError(t, err)
				w.exec(string(sql))
			}
		}
	}
	w.exec("UPDATE schema_migrations SET version = $1, dirty = false", was)
	meal(old, "2030-01-03")
	p.must(old, "GET", month, nil)
	again := w.start(w.url, migrates)
	require.Equal(t, now, w.one("SELECT version FROM schema_migrations"))
	meal(again, "2030-01-04")
	require.EqualValues(t, 4, w.one("SELECT count(*) FROM meal_plans"))
}
