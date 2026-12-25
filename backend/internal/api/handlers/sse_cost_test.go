package handlers

import (
	"bufio"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"runtime"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// An app that is open and says nothing costs a small machine little: each
// one kept what serving a request takes (45 kB with its buffers, its contexts
// and a goroutine as deep as the middleware), so memory ran out long before
// anything else did on a Raspberry Pi.
func TestAnOpenAppCostsLittleMemory(t *testing.T) {
	clearTables(t)
	hub := sse.NewWithLimits(0, 0)
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), &captureMailService{})
	r := chi.NewRouter()
	r.Route("/api/v1", NewSSEHandler(hub, testJWT, userSvc, newTestGroupRepo()).RegisterRoutes)
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)
	owner := createTestUser(t, "stream-cost@example.com", "Password123!")
	group := newStreamHousehold(t, owner)
	request := "GET /api/v1/events?presence=delta&group_id=" + group.ID.String() + " HTTP/1.1\r\nHost: mitlist\r\nAuthorization: Bearer " +
		generateTestToken(owner.ID) + "\r\nUser-Agent: Dart/3.6 (dart:io)\r\nAccept: text/event-stream\r\n\r\n"

	used := func() uint64 {
		runtime.GC()
		runtime.GC()
		var m runtime.MemStats
		runtime.ReadMemStats(&m)
		return m.HeapAlloc + m.StackInuse
	}
	open := func(n int) []net.Conn {
		conns := make([]net.Conn, n)
		for i := range conns {
			conn, err := net.Dial("tcp", srv.Listener.Addr().String())
			require.NoError(t, err)
			t.Cleanup(func() { _ = conn.Close() })
			_, err = io.WriteString(conn, request)
			require.NoError(t, err)
			conns[i] = conn
		}
		buf := make([]byte, 4096)
		for _, conn := range conns {
			require.NoError(t, conn.SetReadDeadline(time.Now().Add(20*time.Second)))
			var said string
			for !strings.Contains(said, "presence:state") {
				n, err := conn.Read(buf)
				require.NoError(t, err)
				said += string(buf[:n])
			}
			require.True(t, strings.HasPrefix(said, "HTTP/1.1 200 OK\r\n"), said)
		}
		return conns
	}
	open(10) // what the first ones make once
	const apps = 400
	before := used()
	open(apps)
	time.Sleep(200 * time.Millisecond) // the goroutines that opened them end
	each := (float64(used()) - float64(before)) / apps / 1024
	t.Logf("%.1f kB for each open app", each)
	require.Less(t, each, 16.0)
}

// What the middleware put on the answer reaches the browser on the stream
// too: without its CORS headers a web app cannot read it.
func TestEventStreamKeepsTheMiddlewaresHeaders(t *testing.T) {
	clearTables(t)
	hub := sse.New()
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), &captureMailService{})
	r := chi.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Access-Control-Allow-Origin", "https://app.example.com")
			next.ServeHTTP(w, r)
		})
	})
	r.Route("/api/v1", NewSSEHandler(hub, testJWT, userSvc, newTestGroupRepo()).RegisterRoutes)
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)
	owner := createTestUser(t, "stream-head-cors@example.com", "Password123!")
	group := newStreamHousehold(t, owner)

	for _, proto := range []string{"HTTP/1.1", "HTTP/1.0"} {
		conn, err := net.Dial("tcp", srv.Listener.Addr().String())
		require.NoError(t, err)
		require.NoError(t, conn.SetDeadline(time.Now().Add(10*time.Second)))
		_, err = io.WriteString(conn, "GET /api/v1/events?group_id="+group.ID.String()+" "+proto+"\r\nHost: mitlist\r\nAuthorization: Bearer "+generateTestToken(owner.ID)+"\r\n\r\n")
		require.NoError(t, err)
		res, err := http.ReadResponse(bufio.NewReader(conn), nil)
		require.NoError(t, err)
		require.Equal(t, http.StatusOK, res.StatusCode)
		require.Equal(t, "https://app.example.com", res.Header.Get("Access-Control-Allow-Origin"))
		require.Equal(t, "text/event-stream", res.Header.Get("Content-Type"))
		require.Equal(t, proto == "HTTP/1.1", len(res.TransferEncoding) == 1, "an HTTP/1.0 proxy is not sent chunks")
		body := bufio.NewReader(res.Body)
		require.Equal(t, ": ping", nextFrame(t, body))
		require.Contains(t, nextFrame(t, body), "presence:state")

		// An event reaches it, and the end of the server is a clean end.
		hub.Publish(group.ID.String(), sse.Event{Type: "list:updated", Payload: []byte(`{"list_id":"x"}`), Transient: true})
		require.Contains(t, nextFrame(t, body), "list:updated")
		_ = conn.Close()
	}
	require.Eventually(t, func() bool { return len(hub.OnlineUserIDs(group.ID.String())) == 0 }, 5*time.Second, 10*time.Millisecond,
		"an app that hung up is still shown as here")
}
