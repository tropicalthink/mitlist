package faults

import (
	"fmt"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// The database goes away for longer than ten retries take, then comes back:
// a restart, a failover, a full disk. Every change people made meanwhile is
// saved once, and nobody is signed out.
func TestDatabaseOutageLosesNothing(t *testing.T) {
	w := newWorld(t)
	line := w.wire()
	n := w.start(line.url(w))
	h := w.home(n, 3)

	const each = 12
	var wg sync.WaitGroup
	errs := make(chan error, 100)
	for i, p := range h.people {
		wg.Go(func() {
			for j := range each {
				a, err := p.outbox(func() *node { return n }, "POST", "/expenses", h.expense(p, 1000+j, fmt.Sprintf("e%d-%d", i, j)), 60*time.Second)
				if err != nil {
					errs <- fmt.Errorf("expense: %w (%s)", err, a.body)
				}
				if _, err := p.outbox(func() *node { return n }, "POST", "/lists/"+h.list+"/items", map[string]any{"name": fmt.Sprintf("i%d-%d", i, j), "quantity": 1}, 60*time.Second); err != nil {
					errs <- fmt.Errorf("item: %w", err)
				}
			}
		})
	}
	time.Sleep(150 * time.Millisecond)
	for range 3 {
		line.cut()
		time.Sleep(200 * time.Millisecond)
	}
	line.down()
	time.Sleep(8 * time.Second)
	line.up()
	back := time.Now()
	wg.Wait()
	t.Logf("everything sent %s after the database was back", time.Since(back).Round(time.Millisecond))
	close(errs)
	for err := range errs {
		t.Error(err)
	}
	for _, status := range []int{401, 403, 404, 500} {
		var c int64
		for _, p := range h.people {
			c += p.count(status)
		}
		if c != 0 {
			t.Errorf("%d answers of %d during the outage", c, status)
		}
	}
	require.EqualValues(t, each*3, w.one("SELECT count(*) FROM expenses"))
	require.EqualValues(t, each*3, w.one("SELECT count(DISTINCT description) FROM expenses"))
	require.EqualValues(t, each*3, w.one("SELECT count(*) FROM list_items"))
	w.moneyAddsUp()
}

// The database's machine vanishes without a word (power, network): requests
// must be told so before the app gives up on them, and the node must serve
// again as soon as it is back.
func TestDatabaseVanishesWithoutAWord(t *testing.T) {
	w := newWorld(t)
	line := w.wire()
	n := w.start(line.url(w))
	h := w.home(n, 1)
	p := h.people[0]

	line.freeze()
	var slowest atomic.Int64
	var wg sync.WaitGroup
	for range 40 {
		wg.Go(func() {
			start := time.Now()
			a := p.do(n, "GET", "/lists?group_id="+h.group, "", nil)
			if a.status != 503 {
				t.Errorf("answered %d %s %v", a.status, a.body, a.err)
			}
			if d := int64(time.Since(start)); d > slowest.Load() {
				slowest.Store(d)
			}
		})
	}
	wg.Wait()
	t.Logf("slowest answer while frozen: %s", time.Duration(slowest.Load()))
	line.down()
	line.up()
	start := time.Now()
	eventually(t, 30*time.Second, "serving again", func() bool {
		return p.do(n, "GET", "/lists?group_id="+h.group, "", nil).status == 200
	})
	t.Logf("serving %s after the database was back", time.Since(start).Round(time.Millisecond))
}
