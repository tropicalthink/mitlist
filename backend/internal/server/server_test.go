package server

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// testPool connects to TEST_DATABASE_URL. Without a database the test is
// skipped locally and fails in CI, as in the handler tests.
func testPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		url = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, url)
	if err == nil {
		err = pool.Ping(ctx)
	}
	if err != nil {
		if os.Getenv("CI") != "" {
			t.Fatalf("test database unavailable in CI: %v", err)
		}
		t.Skipf("test database unavailable: %v", err)
	}
	return pool
}

// A SIGTERM must stop the API within seconds even while an event stream is
// open and the hub is listening for other instances' events: main closes the
// database pool after Shutdown returns, and that waits for every borrowed
// connection to come back.
func TestShutdownEndsEventStreamsAndReleasesTheDatabase(t *testing.T) {
	pool := testPool(t)
	cfg := &config.Config{Port: "0", Environment: "test", APIPrefix: "/api", FrontendURL: "http://localhost:5173"}
	cnt := container.New(cfg, pool, logger.New("test"))
	srv := New(cfg, cnt, nil)

	stream := cnt.SSEHub().Subscribe("group-1", "user-1")
	require.Eventually(t, func() bool { return pool.Stat().AcquiredConns() == 1 },
		5*time.Second, 10*time.Millisecond, "the hub never started listening on its own connection")

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	require.NoError(t, srv.Shutdown(ctx))

	select {
	case _, open := <-stream:
		require.False(t, open, "shutdown delivered an event instead of ending the stream")
	case <-time.After(time.Second):
		t.Fatal("shutdown left an open event stream running")
	}

	closed := make(chan struct{})
	go func() {
		db.Close(pool)
		close(closed)
	}()
	select {
	case <-closed:
	case <-time.After(5 * time.Second):
		t.Fatal("the database pool was still held 5s after shutdown")
	}
}
