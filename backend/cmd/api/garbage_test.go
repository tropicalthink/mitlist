package main

import (
	"bytes"
	"compress/gzip"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"runtime"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// What the everyday requests leave behind for the garbage collector, through
// the whole server (plans/074). A small machine spends a good part of its one
// core on it, and nothing else shows when a middleware starts copying what
// it should pass on. The limits are about half above what each takes today.
func TestGarbagePerRequest(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Garbage")
	// A list as long as a big shop.
	for i := range 60 {
		r := s.do("POST", "/api/v1/lists/"+h.ids["list"]+"/items", map[string]any{"name": fmt.Sprintf("thing %d", i), "quantity": 1}, h.ownerTok)
		require.Less(t, r.status, 300, "%s", r.body)
	}
	for _, c := range []struct {
		name, path string
		kB         float64
	}{
		{"nothing to do", "/api/v1/oauth/providers", 20},
		{"a small answer", "/api/v1/notifications/unread-count?group_id=" + h.ids["group"], 36},
		{"a long list", "/api/v1/lists/" + h.ids["list"] + "/items?limit=500&offset=0", 130},
		{"Home", "/api/v1/groups/" + h.ids["group"] + "/home?date=" + time.Now().Format(time.DateOnly), 115},
	} {
		send := func() {
			req := httptest.NewRequest(http.MethodGet, c.path, nil)
			req.Header.Set("Authorization", "Bearer "+h.ownerTok)
			req.Header.Set("Accept-Encoding", "gzip")
			s.n++
			req.RemoteAddr = fmt.Sprintf("10.9.%d.%d:4000", s.n>>8&255, s.n&255)
			rec := &sink{header: http.Header{}}
			s.handler.ServeHTTP(rec, req)
			require.Equal(t, http.StatusOK, rec.status, c.path)
		}
		const n = 100
		for range 20 {
			send()
		}
		var was, now runtime.MemStats
		runtime.ReadMemStats(&was)
		for range n {
			send()
		}
		runtime.ReadMemStats(&now)
		kB := float64(now.TotalAlloc-was.TotalAlloc) / n / 1024
		t.Logf("%-16s %6.1f kB, %4d allocations", c.name, kB, (now.Mallocs-was.Mallocs)/n)
		if kB > c.kB {
			t.Errorf("%s leaves %.1f kB of garbage, its limit is %.0f", c.name, kB, c.kB)
		}
	}

	// And what was packed small is what was asked for.
	req := httptest.NewRequest(http.MethodGet, "/api/v1/lists/"+h.ids["list"]+"/items?limit=500&offset=0", nil)
	req.Header.Set("Authorization", "Bearer "+h.ownerTok)
	req.Header.Set("Accept-Encoding", "gzip")
	rec := httptest.NewRecorder()
	s.handler.ServeHTTP(rec, req)
	require.Equal(t, "gzip", rec.Header().Get("Content-Encoding"))
	packed, err := gzip.NewReader(rec.Body)
	require.NoError(t, err)
	got, err := io.ReadAll(packed)
	require.NoError(t, err)
	plain := s.do(http.MethodGet, "/api/v1/lists/"+h.ids["list"]+"/items?limit=500&offset=0", nil, h.ownerTok)
	require.True(t, bytes.Equal(plain.body, got))
}

// sink takes an answer without keeping it.
type sink struct {
	header http.Header
	status int
}

func (s *sink) Header() http.Header         { return s.header }
func (s *sink) Write(b []byte) (int, error) { return len(b), nil }
func (s *sink) WriteHeader(status int)      { s.status = status }
