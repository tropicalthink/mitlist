// Package safego runs work outside a request. A panic in a goroutine of its
// own ends the whole process, everyone's requests with it; here it ends that
// piece of work and is reported.
package safego

import (
	"context"
	"fmt"
	"runtime/debug"
	"sync/atomic"
	"time"

	"github.com/getsentry/sentry-go"
	"github.com/rs/zerolog/log"
)

var running atomic.Int64

// Go runs fn in a goroutine that shutdown waits for (Wait).
func Go(what string, fn func()) {
	running.Add(1)
	go func() {
		defer running.Add(-1)
		_ = Run(what, fn)
	}()
}

// Run runs fn here and turns a panic into an error, reported once.
func Run(what string, fn func()) (err error) {
	defer func() {
		if rec := recover(); rec != nil {
			err = fmt.Errorf("%s: panic: %v", what, rec)
			sentry.CurrentHub().Clone().Recover(rec)
			log.Error().Bool("_sentry_skip", true).Str("work", what).Interface("panic", rec).
				Str("stack", string(debug.Stack())).Msg("panic outside a request recovered")
		}
	}()
	fn()
	return nil
}

// Wait waits for the work Go started, until ctx ends. It reports whether all
// of it finished.
func Wait(ctx context.Context) bool {
	for running.Load() > 0 {
		select {
		case <-ctx.Done():
			return false
		case <-time.After(20 * time.Millisecond):
		}
	}
	return true
}
