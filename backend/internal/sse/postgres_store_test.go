package sse

import (
	"context"
	"errors"
	"os"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"
)

// A node keeps relaying the other node's events after its listening
// connection drops while the database refuses new connections for a moment,
// and passes on what was written in between. Before, the relay gave up for
// good: its streams stopped showing housemates' changes until a restart,
// with keep-alives hiding it from the app.
func TestWatchSurvivesADatabaseOutage(t *testing.T) {
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		url = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	writer, err := pgxpool.New(ctx, url)
	if err == nil {
		err = writer.Ping(ctx)
	}
	if err != nil {
		if os.Getenv("CI") != "" {
			t.Fatalf("test database unavailable in CI: %v", err)
		}
		t.Skipf("test database unavailable: %v", err)
	}
	defer writer.Close()
	var groupID string
	if err := writer.QueryRow(ctx, `SELECT id::text FROM groups LIMIT 1`).Scan(&groupID); err != nil {
		t.Skipf("no household in the test database: %v", err)
	}

	const app = "sse-watch-outage-test"
	var down atomic.Bool
	cfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	cfg.ConnConfig.RuntimeParams["application_name"] = app
	cfg.BeforeConnect = func(context.Context, *pgx.ConnConfig) error {
		if down.Load() {
			return errors.New("database unreachable")
		}
		return nil
	}
	listening, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	defer listening.Close()

	watchCtx, stopWatching := context.WithCancel(ctx)
	defer stopWatching()
	events, err := NewPostgresStore(listening, "node-a").Watch(watchCtx)
	require.NoError(t, err)
	other := NewPostgresStore(writer, "node-b")
	// Listening once an event written by the other node comes through.
	ready := false
	for i := 0; i < 50 && !ready; i++ {
		probe, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:ready"})
		require.NoError(t, err)
		timeout := time.After(100 * time.Millisecond)
	drain:
		for {
			select {
			case event := <-events:
				if event.ID == probe.ID {
					ready = true
					break drain
				}
			case <-timeout:
				break drain
			}
		}
	}
	require.True(t, ready, "the relay never started listening")

	down.Store(true)
	_, err = writer.Exec(ctx, `SELECT pg_terminate_backend(pid) FROM pg_stat_activity
		WHERE application_name = $1`, app)
	require.NoError(t, err)
	time.Sleep(1500 * time.Millisecond)
	missed, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:missed"})
	require.NoError(t, err)
	down.Store(false)
	heard, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:heard"})
	require.NoError(t, err)

	got := map[string]bool{}
	deadline := time.After(10 * time.Second)
	for !got[missed.ID] || !got[heard.ID] {
		select {
		case event, open := <-events:
			require.True(t, open, "the relay stopped for good after the outage")
			got[event.ID] = true
		case <-deadline:
			t.Fatalf("after the outage the relay passed on %v, want events %s and %s", got, missed.ID, heard.ID)
		}
	}
}
