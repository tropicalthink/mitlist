package middleware

import (
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestLimiterTokenBucket(t *testing.T) {
	limiter := NewLimiter()
	if !limiter.Allow("household", 2, 1, 100) {
		t.Fatal("first request should be allowed")
	}
	if !limiter.Allow("household", 2, 1, 100) {
		t.Fatal("second request should be allowed")
	}
	if limiter.Allow("household", 2, 1, 100) {
		t.Fatal("third request should be limited")
	}
	if !limiter.Allow("household", 2, 1, 101) {
		t.Fatal("one token should refill after one second")
	}
}

func TestLimiterReset(t *testing.T) {
	limiter := NewLimiter()
	if !limiter.Allow("login", 1, 1, 100) || limiter.Allow("login", 1, 1, 100) {
		t.Fatal("expected the bucket to become exhausted")
	}
	limiter.Reset("login")
	if !limiter.Allow("login", 1, 1, 100) {
		t.Fatal("reset should restore a fresh bucket")
	}
}

func TestLimiterBoundsUniqueKeys(t *testing.T) {
	limiter := NewLimiter()
	for i := 0; i <= maxRateLimitBuckets; i++ {
		limiter.Allow(string(rune(i)), 1, 1, 100)
	}
	if got := len(limiter.buckets); got > maxRateLimitBuckets {
		t.Fatalf("bucket count = %d, want at most %d", got, maxRateLimitBuckets)
	}
}

func TestLimiterEvictsLeastRecentlyUsedBucket(t *testing.T) {
	limiter := NewLimiter()
	limiter.Allow("kept", 2, 1, 100)
	limiter.Allow("evicted", 2, 1, 100)
	for i := 0; i < maxRateLimitBuckets-2; i++ {
		limiter.Allow("filler-"+strconv.Itoa(i), 2, 1, 100)
	}

	// Refresh the oldest bucket, leaving "evicted" as least recently used.
	limiter.Allow("kept", 2, 1, 100)
	limiter.Allow("new", 2, 1, 100)

	if _, ok := limiter.buckets["kept"]; !ok {
		t.Fatal("recently used bucket was evicted")
	}
	if _, ok := limiter.buckets["evicted"]; ok {
		t.Fatal("least recently used bucket was retained")
	}
	if _, ok := limiter.buckets["new"]; !ok {
		t.Fatal("new bucket was not retained")
	}
}

func TestLimiterConcurrentChurnKeepsIndexConsistent(t *testing.T) {
	limiter := NewLimiter()
	var wg sync.WaitGroup
	for worker := 0; worker < 16; worker++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			for i := 0; i < 2_000; i++ {
				key := "worker-" + strconv.Itoa(worker) + "-" + strconv.Itoa(i)
				limiter.Allow(key, 2, 1, float64(i))
				limiter.Allow("shared", 2, 1, float64(i))
				if i%17 == 0 {
					limiter.Reset(key)
				}
			}
		}(worker)
	}
	wg.Wait()

	if got := len(limiter.buckets); got > maxRateLimitBuckets {
		t.Fatalf("bucket count = %d, want at most %d", got, maxRateLimitBuckets)
	}
	seen := make(map[*bucketState]bool, len(limiter.buckets))
	var newer *bucketState
	for state := limiter.mostRecent; state != nil; state = state.older {
		if seen[state] {
			t.Fatal("recency list contains a cycle")
		}
		seen[state] = true
		if state.newer != newer {
			t.Fatal("recency list has inconsistent links")
		}
		if limiter.buckets[state.key] != state {
			t.Fatal("recency list contains a bucket missing from the index")
		}
		newer = state
	}
	if newer != limiter.leastRecent {
		t.Fatal("least-recent pointer does not match the recency list")
	}
	if len(seen) != len(limiter.buckets) {
		t.Fatalf("recency list has %d entries for %d indexed buckets", len(seen), len(limiter.buckets))
	}
}

func BenchmarkLimiterUniqueKeyChurn(b *testing.B) {
	limiter := NewLimiter()
	for i := 0; i < maxRateLimitBuckets; i++ {
		limiter.Allow("seed-"+strconv.Itoa(i), 1, 1, 100)
	}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		limiter.Allow("spray-"+strconv.Itoa(i), 1, 1, 100)
	}
}

// Signed local-storage file URLs are exempt from the per-IP budget (one
// request per photo would drain it); everything else under the API is not.
func TestShouldSkipLocalFiles(t *testing.T) {
	if !shouldSkip("/api/v1/files/groups/g/attachments/a/x.jpg", "/api") {
		t.Error("local file route should skip the IP rate limit")
	}
	if shouldSkip("/api/v1/lists", "/api") || shouldSkip("/api/v1/filesx", "/api") {
		t.Error("only the files route may skip the IP rate limit")
	}
}

func statusesFrom(t *testing.T, ip, path string, times int) map[int]int {
	t.Helper()
	handler := RateLimit("/api")(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))
	got := map[int]int{}
	for range times {
		req := httptest.NewRequest(http.MethodPost, path, strings.NewReader("{}"))
		req.RemoteAddr = ip + ":1234"
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		got[rec.Code]++
	}
	return got
}

// Housemates on one wifi open the app and join together: a load each trades
// its refresh token in, and each phone makes a guest. Neither spends the
// budget that slows password guesses.
func TestRateLimitLetsAHouseholdInTogether(t *testing.T) {
	const ip = "203.0.113.77"
	require.Equal(t, map[int]int{http.StatusOK: 12}, statusesFrom(t, ip, "/api/v1/auth/guest", 12))
	require.Equal(t, map[int]int{http.StatusOK: 40}, statusesFrom(t, ip, "/api/v1/auth/token/refresh", 40))
	require.Equal(t, map[int]int{http.StatusOK: 200}, statusesFrom(t, ip, "/api/v1/lists", 200))
	require.Equal(t,
		map[int]int{http.StatusOK: authIPCapacity, http.StatusTooManyRequests: 5},
		statusesFrom(t, ip, "/api/v1/auth/password-reset", authIPCapacity+5))
}

// A request that stands for many is counted whole or not at all: refused, it
// has spent nothing, so the next try is not further from being let through.
func TestLimiterCountsManyAtOnceOrNone(t *testing.T) {
	limiter := NewLimiter()
	ok, _ := limiter.AllowN("person", 10, 1, 100, 6)
	require.True(t, ok)
	ok, wait := limiter.AllowN("person", 10, 1, 100, 6)
	require.False(t, ok)
	require.InDelta(t, 2, wait, 0.001, "four are left, six are asked: two seconds")
	ok, _ = limiter.AllowN("person", 10, 1, 100, 4)
	require.True(t, ok, "the refusal spent nothing")
	ok, _ = limiter.AllowN("person", 10, 1, 100, 1)
	require.False(t, ok)
	ok, _ = limiter.AllowN("person", 10, 1, 106, 6)
	require.True(t, ok)
	// More than a full budget is asked as a full one, so it can ever pass.
	ok, _ = limiter.AllowN("other", 10, 1, 100, 50)
	require.True(t, ok)
}

// One IPv6 network is one caller to the per-address budget, as one IPv4
// address is; another network is another caller.
func TestRateLimitCountsANetworkAsOneCaller(t *testing.T) {
	handler := RateLimit("/api")(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	}))
	send := func(addr string) int {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/lists", nil)
		req.RemoteAddr = addr
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec.Code
	}
	last := 0
	for i := range ipCapacity + 50 {
		last = send("[2001:db8:77:1:" + strconv.FormatInt(int64(i+1), 16) + "::9]:4000")
	}
	require.Equal(t, http.StatusTooManyRequests, last)
	require.Equal(t, http.StatusNoContent, send("[2001:db8:77:2::9]:4000"))
	require.Equal(t, "2001:db8:77:1::/64", LimitAddress(&http.Request{RemoteAddr: "[2001:db8:77:1:aa:bb:cc:dd]:1"}))
	require.Equal(t, "203.0.113.9", LimitAddress(&http.Request{RemoteAddr: "203.0.113.9:1"}))
}
