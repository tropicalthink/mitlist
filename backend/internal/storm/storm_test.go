package storm

import (
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

var all = map[string]int{"people": 1, "lists": 1, "money": 1, "chores": 1, "kitchen": 1, "board": 1, "time": 1}

// mixes are the kinds of life. Each seed is lived in each mix asked for.
var mixes = []mix{
	{name: "whole", weight: all},
	{name: "money", weight: map[string]int{"money": 3, "people": 2, "time": 1, "lists": 1}},
	{name: "house", weight: map[string]int{"chores": 3, "kitchen": 2, "people": 2, "time": 1, "board": 1}},
	{name: "bad", weight: all, bad: true},
	{name: "live", weight: all, live: true, people: 4},
	{name: "crowd", weight: all, crowd: true, people: 5},
	{name: "crowdbad", weight: all, crowd: true, bad: true, people: 7},
}

// TestStorm lives many lives. Without STORM_SEEDS it is the short run.
func TestStorm(t *testing.T) {
	first := newWorld(t)
	from, to := seeds(t, 2)
	length := env("STORM_STEPS", 60)
	if os.Getenv("STORM_SEEDS") == "" {
		length = env("STORM_STEPS", 45) // the short run
	}
	type job struct {
		seed int64
		m    mix
	}
	jobs := make(chan job)
	var lived, bad atomic.Int64
	var wg sync.WaitGroup
	var mu sync.Mutex
	seen := map[string]int{}
	worlds := []*world{first}
	for i := range env("STORM_WORKERS", 2) {
		w := first
		if i > 0 {
			w = newWorld(t)
			worlds = append(worlds, w)
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			for j := range jobs {
				l := w.live(j.seed, j.m, steps(length), true)
				lived.Add(1)
				if len(l.faults) == 0 {
					continue
				}
				bad.Add(1)
				kind := j.m.name + ": " + kindOf(l.faults[0])
				mu.Lock()
				seen[kind]++
				again := seen[kind]
				mu.Unlock()
				if again > 1 {
					t.Errorf("seed %d of %s: again: %s", j.seed, j.m.name, l.faults[0])
					continue
				}
				left, best := steps(length), l
				if os.Getenv("STORM_SHRINK") != "0" && !j.m.crowd {
					left, best = w.shrink(j.seed, j.m, left, l, time.Now().Add(time.Duration(env("STORM_SHRINK_SECONDS", 40))*time.Second))
				}
				t.Errorf("seed %d of %s, %d steps:\n  %s\n%s\nTo live it again: STORM_SEEDS=%d STORM_MIX=%s STORM_STEPS=%d", j.seed, j.m.name, len(left),
					strings.Join(best.faults[:min(len(best.faults), 6)], "\n  "), best.tell(env("STORM_TAIL", 25)), j.seed, j.m.name, length)
			}
		}()
	}
	start := time.Now()
	for seed := from; seed <= to; seed++ {
		for _, m := range mixes {
			if only := os.Getenv("STORM_MIX"); only == "" || strings.Contains(","+only+",", ","+m.name+",") {
				jobs <- job{seed, m}
			}
		}
		if seed%10 == 0 {
			fmt.Printf("seed %d, %d lives, %d with a fault, %s\n", seed, lived.Load(), bad.Load(), time.Since(start).Round(time.Second))
		}
	}
	close(jobs)
	wg.Wait()
	if os.Getenv("STORM_TALLY") != "" {
		all := map[string]int{}
		for _, w := range worlds {
			for k, n := range w.tally {
				all[k] += n
			}
		}
		for _, k := range sortedKeys(all) {
			fmt.Printf("tally: %s %d\n", k, all[k])
		}
	}
	for _, w := range worlds {
		for _, line := range w.deadlocks {
			t.Logf("deadlock: %s", line)
		}
	}
	t.Logf("%d lives of %d steps, %d with a fault, %d requests, %s", lived.Load(), length, bad.Load(), requests.Load(), time.Since(start).Round(time.Second))
}
