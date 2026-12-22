package api

import (
	"context"
	"errors"
	"io"
	"net"
	"sync"
	"syscall"
	"time"

	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/puddle/v2"
)

// retryAfterSeconds is what a 503 asks of a client: a database restart or a
// failover takes seconds, and each phone adds its own jitter.
const retryAfterSeconds = "3"

// Unavailable reports a failure of the moment, not of the request: the
// database restarting, failing over, out of connections, too slow, or giving
// up one of two writes that waited for each other. The same request works
// once it has passed, so it is answered 503. A 500 counts against a change
// waiting on a phone, which gives it up after ten: two minutes without a
// database lost what people had done meanwhile.
func Unavailable(err error) bool {
	if err == nil {
		return false
	}
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return transientSQLState(pgErr.Code)
	}
	var connectErr *pgconn.ConnectError
	var netErr net.Error
	return errors.As(err, &connectErr) || errors.As(err, &netErr) ||
		pgconn.SafeToRetry(err) || pgconn.Timeout(err) ||
		errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled) ||
		errors.Is(err, io.ErrUnexpectedEOF) || errors.Is(err, net.ErrClosed) ||
		errors.Is(err, syscall.ECONNRESET) || errors.Is(err, syscall.EPIPE) || errors.Is(err, syscall.ECONNREFUSED) ||
		errors.Is(err, puddle.ErrClosedPool)
}

func transientSQLState(code string) bool {
	switch code {
	case pgerrcode.SerializationFailure, pgerrcode.DeadlockDetected, pgerrcode.LockNotAvailable,
		pgerrcode.QueryCanceled, pgerrcode.IdleInTransactionSessionTimeout,
		// A connection to the old primary after a failover.
		pgerrcode.ReadOnlySQLTransaction:
		return true
	}
	return pgerrcode.IsConnectionException(code) || pgerrcode.IsInsufficientResources(code) ||
		code == pgerrcode.AdminShutdown || code == pgerrcode.CrashShutdown || code == pgerrcode.CannotConnectNow ||
		pgerrcode.IsSystemError(code)
}

// outageReports keeps an outage from sending an error report per request:
// one a minute says it.
var outageReports throttle

type throttle struct {
	mu   sync.Mutex
	last time.Time
}

func (t *throttle) due(now time.Time) bool {
	t.mu.Lock()
	defer t.mu.Unlock()
	if now.Sub(t.last) < time.Minute {
		return false
	}
	t.last = now
	return true
}
