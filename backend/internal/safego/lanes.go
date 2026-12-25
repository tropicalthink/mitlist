package safego

import (
	"context"
	"sync"
)

// Lanes runs work after the request that caused it: what has the same key
// one after another in the order it was given, different keys side by side.
type Lanes struct {
	mu    sync.Mutex
	lanes map[string][]func()
	// waiting counts all of it; past maxWaiting the giver does it itself.
	waiting int
}

const maxWaiting = 4096

// Go puts fn at the end of key's lane. Shutdown waits for it (Wait).
func (l *Lanes) Go(what, key string, fn func()) {
	l.mu.Lock()
	if l.waiting >= maxWaiting {
		l.mu.Unlock()
		_ = Run(what, fn)
		return
	}
	if l.lanes == nil {
		l.lanes = map[string][]func(){}
	}
	lane, busy := l.lanes[key]
	l.lanes[key] = append(lane, fn)
	l.waiting++
	l.mu.Unlock()
	if !busy {
		Go(what, func() { l.run(what, key) })
	}
}

func (l *Lanes) run(what, key string) {
	for {
		l.mu.Lock()
		lane := l.lanes[key]
		if len(lane) == 0 {
			delete(l.lanes, key)
			l.mu.Unlock()
			return
		}
		fn := lane[0]
		l.lanes[key] = lane[1:]
		l.mu.Unlock()
		_ = Run(what, fn)
		l.mu.Lock()
		l.waiting--
		l.mu.Unlock()
	}
}

// Done waits until what is in key's lane now is done, or ctx ends.
func (l *Lanes) Done(ctx context.Context, key string) {
	l.mu.Lock()
	_, busy := l.lanes[key]
	l.mu.Unlock()
	if !busy {
		return
	}
	done := make(chan struct{})
	l.Go("wait for a lane", key, func() { close(done) })
	select {
	case <-done:
	case <-ctx.Done():
	}
}
