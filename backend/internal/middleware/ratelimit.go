package middleware

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"math"
	"net/http"
	"strings"
	"sync"
	"time"
)

const (
	maxRateLimitBuckets = 10_000
	// An address is a household's wifi, an office or a phone carrier's shared
	// one, not a person: opening the app is some 20 requests, and every
	// change a housemate makes is fetched by each phone at home. The per-user
	// budget below holds a single account.
	ipCapacity   = 600
	ipRefillRate = 600.0 / 60.0
	userCapacity = 1000
	// One a second, all day: in a busy household every housemate's change is
	// fetched, and an evening of that used up a budget of 1000 an hour.
	userRefillRate           = 1.0
	authIPCapacity           = 10
	authIPRefillRate         = 10.0 / 60.0
	authIdentifierCapacity   = 5
	authIdentifierRefillRate = 5.0 / 300.0
	// Every page load and app start trades its refresh token in; the token
	// cannot be guessed, so this only keeps a loop off the database.
	refreshIPCapacity   = 120
	refreshIPRefillRate = 120.0 / 60.0
)

type userContextKey struct{}

// signedInUser is where the access log learns who made a request: auth signs
// the request in on a context derived inside the log's handler, which the log
// never sees.
type signedInUser struct{ id string }

type signedInUserKey struct{}

func WithUserID(ctx context.Context, userID string) context.Context {
	if slot, ok := ctx.Value(signedInUserKey{}).(*signedInUser); ok {
		slot.id = userID
	}
	return context.WithValue(ctx, userContextKey{}, userID)
}

func UserIDFromContext(ctx context.Context) string {
	id, _ := ctx.Value(userContextKey{}).(string)
	return id
}

type bucketState struct {
	key        string
	tokens     float64
	lastRefill float64
	newer      *bucketState
	older      *bucketState
}

// Limiter is a bounded in-process token-bucket store. Cloudflare remains the
// first line of IP abuse protection; this protects the Go process without an
// additional datastore.
type Limiter struct {
	mu          sync.Mutex
	buckets     map[string]*bucketState
	mostRecent  *bucketState
	leastRecent *bucketState
}

func NewLimiter() *Limiter {
	return &Limiter{buckets: make(map[string]*bucketState)}
}

var defaultLimiter = NewLimiter()

func (l *Limiter) Allow(key string, capacity int, refillRate float64, now float64) bool {
	ok, _ := l.AllowN(key, capacity, refillRate, now, 1)
	return ok
}

// AllowN counts n requests at once, all or none of them: refused, nothing is
// counted, and wait is how many seconds until they would all be let through.
func (l *Limiter) AllowN(key string, capacity int, refillRate float64, now float64, n int) (ok bool, wait float64) {
	if capacity <= 0 || refillRate <= 0 || n <= 0 {
		return true, 0
	}
	n = min(n, capacity)
	l.mu.Lock()
	defer l.mu.Unlock()

	state, ok := l.buckets[key]
	if !ok {
		if len(l.buckets) >= maxRateLimitBuckets {
			oldest := l.leastRecent
			if oldest != nil {
				l.remove(oldest)
				delete(l.buckets, oldest.key)
			}
		}
		state = &bucketState{key: key, tokens: float64(capacity), lastRefill: now}
		l.markMostRecent(state)
		l.buckets[key] = state
	} else {
		l.markMostRecent(state)
	}
	elapsed := now - state.lastRefill
	if elapsed < 0 {
		elapsed = 0
	}
	state.tokens = min(float64(capacity), state.tokens+elapsed*refillRate)
	state.lastRefill = now
	if need := float64(n); state.tokens < need {
		return false, (need - state.tokens) / refillRate
	}
	state.tokens -= float64(n)
	return true, 0
}

func (l *Limiter) Reset(key string) {
	l.mu.Lock()
	if state, ok := l.buckets[key]; ok {
		l.remove(state)
		delete(l.buckets, key)
	}
	l.mu.Unlock()
}

func (l *Limiter) markMostRecent(state *bucketState) {
	if l.mostRecent == state {
		return
	}
	if state.newer != nil || state.older != nil || l.leastRecent == state {
		l.remove(state)
	}
	state.older = l.mostRecent
	if l.mostRecent != nil {
		l.mostRecent.newer = state
	} else {
		l.leastRecent = state
	}
	l.mostRecent = state
}

func (l *Limiter) remove(state *bucketState) {
	if state.newer != nil {
		state.newer.older = state.older
	} else {
		l.mostRecent = state.older
	}
	if state.older != nil {
		state.older.newer = state.newer
	} else {
		l.leastRecent = state.newer
	}
	state.newer = nil
	state.older = nil
}

func RateLimit(apiPrefix string) func(next http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if shouldSkip(r.URL.Path, apiPrefix) {
				next.ServeHTTP(w, r)
				return
			}
			ip := LimitAddress(r)
			now := float64(time.Now().UnixNano()) / 1e9
			key, capacity, refill := "ratelimit:ip:"+ip, ipCapacity, ipRefillRate
			if isAuthEndpoint(r.URL.Path, apiPrefix) {
				key, capacity, refill = "ratelimit:auth:ip:"+ip, authIPCapacity, authIPRefillRate
			}
			switch strings.TrimPrefix(r.URL.Path, apiPrefix) {
			case "/v1/auth/token/refresh":
				key, capacity, refill = "ratelimit:refresh:ip:"+ip, refreshIPCapacity, refreshIPRefillRate
			case "/v1/auth/guest":
				// Housemates join one after another on the same wifi. How many
				// guests an address may make is GuestService's to say
				// (GUEST_CREATE_IP_HOURLY_LIMIT and the rest), which counts
				// durably and knows a phone's own install from a stranger's.
				key, capacity, refill = "ratelimit:ip:"+ip, ipCapacity, ipRefillRate
			}
			if !defaultLimiter.Allow(key, capacity, refill, now) {
				writeRateLimitError(w)
				return
			}
			if isAuthEndpoint(r.URL.Path, apiPrefix) {
				if identifier := authIdentifier(r); identifier != "" {
					identifierKey := "ratelimit:auth:identifier:" + endpointName(r.URL.Path, apiPrefix) + ":" + identifier
					if endpointName(r.URL.Path, apiPrefix) == "login" {
						// Per address and client: a stranger's guesses
						// must not spend the owner's sign-ins. The service
						// caps guessing on the address across clients.
						identifierKey += ":" + ip
					}
					if !defaultLimiter.Allow(identifierKey, authIdentifierCapacity, authIdentifierRefillRate, now) {
						writeRateLimitError(w)
						return
					}
				}
			}
			next.ServeHTTP(w, r)
		})
	}
}

func UserRateLimit() func(next http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			userID := UserIDFromContext(r.Context())
			if userID != "" && !defaultLimiter.Allow(
				"ratelimit:user:"+userID, userCapacity, userRefillRate,
				float64(time.Now().UnixNano())/1e9,
			) {
				writeRateLimitError(w)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// AllowUser counts n more requests of ctx's user, and says whether they may be
// made.
func AllowUser(ctx context.Context, n int) bool {
	ok, _ := AllowUserOrWait(ctx, n)
	return ok
}

// AllowUserOrWait counts n more requests of ctx's user, all or none of them.
// Refused, nothing is counted, and wait is when they would all be let
// through: a request that stands for many is not kept out for good by the
// tries it makes meanwhile.
func AllowUserOrWait(ctx context.Context, n int) (ok bool, wait time.Duration) {
	userID := UserIDFromContext(ctx)
	if userID == "" {
		return true, 0
	}
	ok, seconds := defaultLimiter.AllowN("ratelimit:user:"+userID, userCapacity, userRefillRate, float64(time.Now().UnixNano())/1e9, n)
	return ok, time.Duration(math.Ceil(seconds)) * time.Second
}

func CheckLimit(key string, capacity int, refillRate float64, now ...float64) bool {
	t := float64(time.Now().UnixNano()) / 1e9
	if len(now) > 0 {
		t = now[0]
	}
	return defaultLimiter.Allow(key, capacity, refillRate, t)
}

func ResetLimit(key string) { defaultLimiter.Reset(key) }

func writeRateLimitError(w http.ResponseWriter) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusTooManyRequests)
	_, _ = w.Write([]byte(`{"error":"rate limit exceeded"}`))
}

func isAuthEndpoint(path, apiPrefix string) bool {
	for _, p := range []string{
		apiPrefix + "/v1/auth/login", apiPrefix + "/v1/auth/register",
		apiPrefix + "/v1/auth/verify-email", apiPrefix + "/v1/auth/password-reset",
		apiPrefix + "/v1/auth/password-reset/confirm", apiPrefix + "/v1/auth/guest",
		apiPrefix + "/v1/auth/token/refresh",
	} {
		if strings.HasPrefix(path, p) {
			return true
		}
	}
	return false
}

func endpointName(path, apiPrefix string) string {
	name := strings.TrimPrefix(path, apiPrefix+"/v1/auth/")
	return strings.ReplaceAll(name, "/", ":")
}

// authIdentifier extracts and hashes an email from an auth request. Hashing
// keeps raw addresses out of in-process limiter keys while combining a stable
// account-level budget with the IP budget above. The body is restored for the
// downstream handler.
func authIdentifier(r *http.Request) string {
	if r.Body == nil || r.Method == http.MethodGet {
		return ""
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 8<<10))
	if err != nil {
		return ""
	}
	r.Body = io.NopCloser(bytes.NewReader(body))
	var payload struct {
		Email string `json:"email"`
	}
	if json.Unmarshal(body, &payload) != nil {
		return ""
	}
	email := strings.ToLower(strings.TrimSpace(payload.Email))
	if email == "" {
		return ""
	}
	digest := sha256.Sum256([]byte(email))
	return hex.EncodeToString(digest[:])
}

func shouldSkip(path, apiPrefix string) bool {
	return path == "/healthz" || path == "/readyz" || strings.HasPrefix(path, "/internal/health") ||
		// Local-disk file storage: a household's photo grid loads one signed
		// URL per image, which against S3 never touches this API and here
		// would drain the shared per-IP budget. Each request is HMAC-verified
		// before any disk access, so an unsigned flood costs one hash apiece.
		strings.HasPrefix(path, apiPrefix+"/v1/files/")
}
