package db

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The pool keeps a warm pair of connections and recycles each about once a
// day, spread out, instead of reconnecting (and re-preparing every
// statement) every hour.
func TestApplyDefaults_KeepsConnectionsForADay(t *testing.T) {
	cfg, err := pgxpool.ParseConfig("postgres://u:p@localhost:5432/db")
	require.NoError(t, err)
	applyDefaults(cfg)

	require.GreaterOrEqual(t, cfg.MinConns, int32(2))
	require.GreaterOrEqual(t, cfg.MaxConnLifetime, 24*time.Hour)
	require.Positive(t, cfg.MaxConnLifetimeJitter)
}

// An idle connection is used without asking Postgres first, and one Postgres
// closed meanwhile is still noticed.
func TestIdleConnections_AreCheckedWithoutARoundTrip(t *testing.T) {
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL is not set")
	}
	cfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	applyDefaults(cfg)
	cfg.MaxConns, cfg.MinConns, cfg.MinIdleConns = 1, 0, 0
	ctx := context.Background()
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	defer pool.Close()

	pid := func() (pid int) {
		require.NoError(t, pool.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&pid))
		return pid
	}
	first := pid()
	conn, err := pool.Acquire(ctx)
	require.NoError(t, err)
	idle := pgxpool.ShouldPingParams{Conn: conn.Conn(), IdleDuration: time.Hour}
	require.False(t, cfg.ShouldPing(ctx, idle), "an open connection needs no ping")

	other, err := pgxpool.New(ctx, url)
	require.NoError(t, err)
	defer other.Close()
	_, err = other.Exec(ctx, "SELECT pg_terminate_backend($1)", first)
	require.NoError(t, err)
	require.Eventually(t, func() bool { return cfg.ShouldPing(ctx, idle) }, 5*time.Second, 10*time.Millisecond)
	conn.Release()

	time.Sleep(1100 * time.Millisecond) // idle long enough to be looked at
	require.NotEqual(t, first, pid())
}

// The same question asked again is not planned again. This one Postgres would:
// for few rows it finds a plan of its own each time a little cheaper.
func TestAStatementIsPlannedOnce(t *testing.T) {
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL is not set")
	}
	cfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	applyDefaults(cfg)
	cfg.MaxConns, cfg.MinConns, cfg.MinIdleConns = 1, 0, 0
	ctx := context.Background()
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	defer pool.Close()
	const question = "SELECT n FROM generate_series(1, 10) n ORDER BY n LIMIT $1"
	for range 20 {
		var n int
		require.NoError(t, pool.QueryRow(ctx, question, 1).Scan(&n))
	}
	var kept, anew int
	require.NoError(t, pool.QueryRow(ctx, "SELECT generic_plans, custom_plans FROM pg_prepared_statements WHERE statement = $1", question).Scan(&kept, &anew))
	require.Equal(t, []int{20, 0}, []int{kept, anew}, "plans kept, plans made anew")
}

// The first connections are made in the background; none may come out closed.
func TestConnectWithRetry_FirstConnectionsWork(t *testing.T) {
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL is not set")
	}
	ctx := context.Background()
	for range 20 {
		cfg, err := pgxpool.ParseConfig(url)
		require.NoError(t, err)
		applyDefaults(cfg)
		pool, err := connectWithRetry(ctx, cfg, logger.New("test"))
		require.NoError(t, err)
		var conns []*pgxpool.Conn
		for range 5 {
			conn, err := pool.Acquire(ctx)
			require.NoError(t, err)
			conns = append(conns, conn)
			_, err = conn.Exec(ctx, "SELECT 1")
			require.NoError(t, err)
		}
		for _, conn := range conns {
			conn.Release()
		}
		pool.Close()
	}
}
