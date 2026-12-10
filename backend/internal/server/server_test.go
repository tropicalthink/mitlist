package server

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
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

func newTestRouterServer(t *testing.T) *Server {
	t.Helper()
	cfg := &config.Config{Port: "0", Environment: "test", APIPrefix: "/api", FrontendURL: "http://localhost:5173"}
	return New(cfg, container.New(cfg, nil, logger.New("test")), nil)
}

func getWithGzip(t *testing.T, url string) *http.Response {
	t.Helper()
	req, err := http.NewRequest(http.MethodGet, url, nil)
	require.NoError(t, err)
	req.Header.Set("Accept-Encoding", "gzip")
	// A transport that leaves the encoding to the test.
	resp, err := (&http.Transport{DisableCompression: true}).RoundTrip(req)
	require.NoError(t, err)
	t.Cleanup(func() { _ = resp.Body.Close() })
	return resp
}

// JSON goes out gzipped to a client that accepts it, and decodes to the same
// document.
func TestJSONResponsesAreCompressed(t *testing.T) {
	srv := newTestRouterServer(t)
	body := `{"items":[` + strings.Repeat(`{"name":"oat milk","quantity":2},`, 200) + `{}]}`
	srv.Router().Get("/json", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, body)
	})
	ts := httptest.NewServer(srv.Router())
	defer ts.Close()

	resp := getWithGzip(t, ts.URL+"/json")
	require.Equal(t, "gzip", resp.Header.Get("Content-Encoding"))
	zr, err := gzip.NewReader(resp.Body)
	require.NoError(t, err)
	got, err := io.ReadAll(zr)
	require.NoError(t, err)
	require.Equal(t, body, string(got))
}

// A response that already carries an encoding is passed through untouched.
func TestEncodedResponsesAreNotCompressedTwice(t *testing.T) {
	srv := newTestRouterServer(t)
	var packed bytes.Buffer
	zw := gzip.NewWriter(&packed)
	_, _ = io.WriteString(zw, `{"already":"gzipped"}`)
	require.NoError(t, zw.Close())
	srv.Router().Get("/packed", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Content-Encoding", "gzip")
		_, _ = w.Write(packed.Bytes())
	})
	ts := httptest.NewServer(srv.Router())
	defer ts.Close()

	resp := getWithGzip(t, ts.URL+"/packed")
	got, err := io.ReadAll(resp.Body)
	require.NoError(t, err)
	require.Equal(t, packed.Bytes(), got)
}

// An event stream is neither compressed nor buffered: each event reaches the
// client while the handler is still running, the way the SSE handler writes
// them (per-write deadline, then flush).
func TestEventStreamsFlushEachEventUncompressed(t *testing.T) {
	srv := newTestRouterServer(t)
	release := make(chan struct{})
	srv.Router().Get("/events", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/event-stream")
		rc := http.NewResponseController(w)
		for _, frame := range []string{"data: one\n\n", "data: two\n\n"} {
			if err := rc.SetWriteDeadline(time.Now().Add(5 * time.Second)); err != nil {
				t.Errorf("set write deadline: %v", err)
				return
			}
			_, _ = io.WriteString(w, frame)
			if err := rc.Flush(); err != nil {
				t.Errorf("flush: %v", err)
				return
			}
			<-release
		}
	})
	ts := httptest.NewServer(srv.Router())
	defer ts.Close()
	defer close(release)

	resp := getWithGzip(t, ts.URL+"/events")
	require.Empty(t, resp.Header.Get("Content-Encoding"))
	lines := make(chan string)
	go func() {
		sc := bufio.NewScanner(resp.Body)
		for sc.Scan() {
			lines <- sc.Text()
		}
		close(lines)
	}()
	for _, want := range []string{"data: one", "data: two"} {
		select {
		case got := <-lines:
			require.Equal(t, want, got)
		case <-time.After(2 * time.Second):
			t.Fatalf("%q did not arrive while the stream was open", want)
		}
		<-lines // blank line ending the event
		release <- struct{}{}
	}
}

// A code being mailed after its response is part of the work in flight:
// shutdown waits for it (within its deadline) instead of dropping the mail.
func TestShutdownWaitsForWorkThatOutlivesItsRequest(t *testing.T) {
	pool := testPool(t)
	cfg := &config.Config{Port: "0", Environment: "test", APIPrefix: "/api", FrontendURL: "http://localhost:5173"}
	cnt := container.New(cfg, pool, logger.New("test"))
	srv := New(cfg, cnt, nil)

	mailed := make(chan struct{})
	release := make(chan struct{})
	srv.drains = append(srv.drains, func(ctx context.Context) bool {
		select {
		case <-release:
			close(mailed)
			return true
		case <-ctx.Done():
			return false
		}
	})
	go func() {
		time.Sleep(100 * time.Millisecond)
		close(release)
	}()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	require.NoError(t, srv.Shutdown(ctx))
	select {
	case <-mailed:
	default:
		t.Fatal("shutdown returned before the background work finished")
	}
	require.NotEmpty(t, srv.drains, "the user service's mail work is drained on shutdown")
	db.Close(pool)
}
