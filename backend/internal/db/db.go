package db

import (
	"context"
	"errors"
	"fmt"
	"net"
	"sync"
	"time"

	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

const (
	defaultMaxConns int32 = 20
	defaultMinConns int32 = 2
	// defaultMinIdleConns are kept open and unused, so a burst (someone opens
	// the app) does not wait for connections to be made.
	defaultMinIdleConns          int32 = 4
	defaultPingTimeout                 = 3 * time.Second
	defaultConnectTimeout              = 10 * time.Second
	defaultMaxConnLifetime             = 24 * time.Hour
	defaultMaxConnLifetimeJitter       = time.Hour
	defaultMaxConnIdleTime             = 30 * time.Minute
	defaultHealthCheckPeriod           = time.Minute
	defaultStatementTimeoutMS          = "10000"
	defaultRetryAttempts               = 5
	defaultRetryInitialBackoff         = 500 * time.Millisecond
	defaultRetryMaxBackoff             = 8 * time.Second
	defaultStatsLogPeriod              = time.Minute
)

var poolLoggers sync.Map

type poolLogger struct {
	stop chan struct{}
	done chan struct{}
}

// New creates a PostgreSQL connection pool from application config.
// It retries initial connectivity with exponential backoff and starts a
// periodic pool-stat logger for operational visibility.
func New(cfg *config.Config) (*pgxpool.Pool, error) {
	log := logger.New(cfg.Environment, logger.WithLevel(cfg.LogLevel))

	poolCfg, err := pgxpool.ParseConfig(cfg.DatabaseURL)
	if err != nil {
		return nil, fmt.Errorf("invalid database url: %w", err)
	}

	applyDefaults(poolCfg)

	pool, err := connectWithRetry(context.Background(), poolCfg, log)
	if err != nil {
		return nil, err
	}

	startStatsLogger(pool, log)
	log.Info().Msg("postgres connected")

	return pool, nil
}

// Close stops db package background work for the pool, then closes it.
// Calling pool.Close directly is safe, but this helper also terminates the
// periodic stats logger started by New.
func Close(pool *pgxpool.Pool) {
	if pool == nil {
		return
	}

	if raw, ok := poolLoggers.LoadAndDelete(pool); ok {
		pl := raw.(*poolLogger)
		close(pl.stop)
		<-pl.done
	}

	pool.Close()
}

func applyDefaults(poolCfg *pgxpool.Config) {
	poolCfg.MaxConns = defaultMaxConns
	poolCfg.MinConns = defaultMinConns
	poolCfg.MinIdleConns = defaultMinIdleConns
	poolCfg.PingTimeout = defaultPingTimeout
	// By default a connection idle for a second is pinged before it is used:
	// a round trip for nearly every request of a quiet server.
	poolCfg.ShouldPing = func(_ context.Context, p pgxpool.ShouldPingParams) bool {
		return p.IdleDuration > time.Second && !quiet(p.Conn.PgConn().Conn())
	}
	poolCfg.MaxConnLifetime = defaultMaxConnLifetime
	poolCfg.MaxConnLifetimeJitter = defaultMaxConnLifetimeJitter
	poolCfg.MaxConnIdleTime = defaultMaxConnIdleTime
	poolCfg.HealthCheckPeriod = defaultHealthCheckPeriod
	poolCfg.ConnConfig.ConnectTimeout = defaultConnectTimeout

	if poolCfg.ConnConfig.RuntimeParams == nil {
		poolCfg.ConnConfig.RuntimeParams = make(map[string]string)
	}
	poolCfg.ConnConfig.RuntimeParams["statement_timeout"] = defaultStatementTimeoutMS
	poolCfg.ConnConfig.RuntimeParams["jit"] = "off"
	// Plan a statement once and keep the plan. Left to choose, Postgres
	// planned a third of the everyday ones anew every time, which took longer
	// than running them (plans/074). A request's queries start from a
	// household, a list or a person, so the best way does not depend on which.
	// What to mind: the plan is made without the values, so a date or an array
	// is guessed at (a third of the table, ten entries).
	poolCfg.ConnConfig.RuntimeParams["plan_cache_mode"] = "force_generic_plan"
	poolCfg.AfterConnect = func(ctx context.Context, conn *pgx.Conn) error {
		boundSession(ctx, conn)
		if conn.IsClosed() {
			return errors.New("connection closed while it was set up")
		}
		return RegisterTypes(ctx, conn)
	}
	poolCfg.ConnConfig.DialFunc = (&net.Dialer{
		// A database host that vanished answers nothing at all: without
		// these, reads wait for it about a quarter of an hour.
		KeepAliveConfig: net.KeepAliveConfig{Enable: true, Idle: 15 * time.Second, Interval: 5 * time.Second, Count: 3},
		Control:         limitUnacknowledged,
	}).DialContext
	closeOnFatal := poolCfg.ConnConfig.OnPgError
	poolCfg.ConnConfig.OnPgError = func(conn *pgconn.PgConn, err *pgconn.PgError) bool {
		// After a failover the old primary may live on as a standby: its
		// connections would refuse every write until they aged out.
		if err.Code == pgerrcode.ReadOnlySQLTransaction {
			return false
		}
		return closeOnFatal == nil || closeOnFatal(conn, err)
	}
}

// boundSession has Postgres end what a vanished node left open: a
// transaction nobody continues keeps its rows locked, and a dead peer is
// otherwise noticed after two hours. Asked for after connecting, not as
// startup parameters, which a connection pooler may refuse; one that
// refuses this too is no worse off.
func boundSession(ctx context.Context, conn *pgx.Conn) {
	_, _ = conn.Exec(ctx, `SELECT set_config('idle_in_transaction_session_timeout', '60s', false),
		set_config('tcp_keepalives_idle', '60', false),
		set_config('tcp_keepalives_interval', '10', false),
		set_config('tcp_keepalives_count', '3', false)`)
}

func connectWithRetry(ctx context.Context, cfg *pgxpool.Config, log *logger.Logger) (*pgxpool.Pool, error) {
	backoff := defaultRetryInitialBackoff
	var lastErr error

	for attempt := 1; attempt <= defaultRetryAttempts; attempt++ {
		// The pool goes on making its first connections with this context, so
		// it is not the attempt's: cancelled halfway, one of them came out
		// closed and failed the first request after a start.
		pool, err := pgxpool.NewWithConfig(ctx, cfg)
		if err == nil {
			attemptCtx, cancel := context.WithTimeout(ctx, defaultConnectTimeout)
			err = pool.Ping(attemptCtx)
			cancel()
		}

		if err == nil {
			return pool, nil
		}

		if pool != nil {
			pool.Close()
		}

		lastErr = err
		if attempt == defaultRetryAttempts {
			break
		}

		log.WithError(err).Warn().
			Int("attempt", attempt).
			Dur("backoff", backoff).
			Msg("postgres connection attempt failed")

		select {
		case <-ctx.Done():
			return nil, fmt.Errorf("postgres connection cancelled: %w", ctx.Err())
		case <-time.After(backoff):
		}

		backoff *= 2
		if backoff > defaultRetryMaxBackoff {
			backoff = defaultRetryMaxBackoff
		}
	}

	return nil, fmt.Errorf("postgres connection failed after %d attempts: %w", defaultRetryAttempts, lastErr)
}

func startStatsLogger(pool *pgxpool.Pool, log *logger.Logger) {
	pl := &poolLogger{
		stop: make(chan struct{}),
		done: make(chan struct{}),
	}
	poolLoggers.Store(pool, pl)

	go func() {
		defer close(pl.done)

		ticker := time.NewTicker(defaultStatsLogPeriod)
		defer ticker.Stop()

		for {
			select {
			case <-ticker.C:
				stats := pool.Stat()
				log.Info().
					Int32("acquired_conns", stats.AcquiredConns()).
					Int32("idle_conns", stats.IdleConns()).
					Int32("total_conns", stats.TotalConns()).
					Int64("acquire_count", stats.AcquireCount()).
					Int64("canceled_acquire_count", stats.CanceledAcquireCount()).
					Int64("empty_acquire_count", stats.EmptyAcquireCount()).
					Int64("new_conns_count", stats.NewConnsCount()).
					Int64("max_lifetime_destroy_count", stats.MaxLifetimeDestroyCount()).
					Int64("max_idle_destroy_count", stats.MaxIdleDestroyCount()).
					Msg("postgres pool stats")
			case <-pl.stop:
				return
			}
		}
	}()
}
