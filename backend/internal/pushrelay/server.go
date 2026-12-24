package pushrelay

import (
	"context"
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"math"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/mitlist-app/mitlist/internal/services/push"
)

// Provider is what the relay sends through: FCM and APNs with the official
// credentials. Errors follow the push package: ErrDeviceUnregistered (or
// ErrAPNSUnregistered) for a dead token, ErrProviderUnavailable for a
// passing failure.
type Provider interface {
	SendFCM(ctx context.Context, msg push.FCMMessage) error
	SendWidgetKit(ctx context.Context, token string) error
}

// ErrUnsupported is a Provider's answer for a kind this relay has no
// credentials for (WidgetKit without an APNs key).
var ErrUnsupported = errors.New("pushrelay: not configured on this relay")

// Config sets up a relay Server.
type Config struct {
	// DataDir holds instances.json, the registered instances.
	DataDir  string
	Provider Provider
	Log      *slog.Logger
	Limits   Limits
	// Revoked instance ids are refused.
	Revoked []string
	// ClientIPHeader is where the proxy in front writes the caller's
	// address; empty without one. It only scopes the registration limit.
	ClientIPHeader string
	// Now is the clock; time.Now when nil.
	Now func() time.Time
}

// Server is the relay's HTTP side.
type Server struct {
	store    *store
	provider Provider
	log      *slog.Logger
	limits   Limits
	revoked  map[string]bool
	ipHeader string
	now      func() time.Time

	mu        sync.Mutex
	instances map[string]*bucket
	tokens    map[[32]byte]*bucket
	addrs     map[string]*bucket
	seen      map[string]time.Time
	lastSweep time.Time
	lastSave  time.Time
}

// NewServer opens the instance store in cfg.DataDir.
func NewServer(cfg Config) (*Server, error) {
	if cfg.Provider == nil {
		return nil, errors.New("pushrelay: a provider is required")
	}
	now := cfg.Now
	if now == nil {
		now = time.Now
	}
	ttl := idleTTL{Used: cfg.Limits.InstanceIdle, Unused: cfg.Limits.UnusedInstanceIdle}
	st, err := openStore(cfg.DataDir, cfg.Limits.MaxInstances, ttl, now())
	if err != nil {
		return nil, err
	}
	log := cfg.Log
	if log == nil {
		log = slog.Default()
	}
	revoked := make(map[string]bool, len(cfg.Revoked))
	for _, id := range cfg.Revoked {
		if id = strings.TrimSpace(id); id != "" {
			revoked[id] = true
		}
	}
	return &Server{
		store: st, provider: cfg.Provider, log: log, limits: cfg.Limits,
		revoked: revoked, ipHeader: cfg.ClientIPHeader, now: now,
		instances: map[string]*bucket{},
		tokens:    map[[32]byte]*bucket{},
		addrs:     map[string]*bucket{},
		seen:      map[string]time.Time{},
	}, nil
}

// Instances is how many instances are registered.
func (s *Server) Instances() int { return s.store.count() }

// Handler serves the relay's routes.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST "+PathRegister, s.handleRegister)
	mux.HandleFunc("POST "+PathPush, s.handlePush)
	// 200, not 204: it is what the check of a self-host up to 1.2.0 asks for.
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = io.WriteString(w, "ok")
	})
	return mux
}

func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	now := s.now()
	if !s.mayRegister(w, r, now) {
		return
	}
	var req RegisterRequest
	if err := decodeStrict(http.MaxBytesReader(w, r.Body, 1<<10), &req); err != nil {
		refuse(w, http.StatusBadRequest, CodeInvalid)
		return
	}
	pub, ok := decodeKey(req.PublicKey)
	if !ok {
		refuse(w, http.StatusBadRequest, CodeInvalid)
		return
	}
	if s.revoked[InstanceID(pub)] {
		refuse(w, http.StatusForbidden, CodeRevoked)
		return
	}
	if !s.register(w, pub, now) {
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RegisterResponse{InstanceID: InstanceID(pub)})
}

// mayRegister spends one registration of the caller's address, or refuses.
func (s *Server) mayRegister(w http.ResponseWriter, r *http.Request, now time.Time) bool {
	ok, wait := s.take(now, func() *bucket { return bucketFor(s.addrs, s.clientAddr(r)) }, s.limits.RegisterPerHour/3600, s.limits.RegisterPerHour)
	if !ok {
		refuseLimited(w, wait)
	}
	return ok
}

// register stores an instance, or refuses.
func (s *Server) register(w http.ResponseWriter, pub ed25519.PublicKey, now time.Time) bool {
	id, added, err := s.store.register(pub, now)
	switch {
	case errors.Is(err, errStoreFull):
		s.log.Warn("registration refused: instance store is full")
		refuse(w, http.StatusServiceUnavailable, CodeFull)
		return false
	case err != nil:
		s.log.Error("registration failed", "err", err)
		refuse(w, http.StatusInternalServerError, CodeProviderError)
		return false
	}
	if added {
		s.log.Info("instance registered", "instance", id)
	}
	return true
}

func (s *Server) handlePush(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxBody))
	if err != nil {
		refuse(w, http.StatusBadRequest, CodeInvalid)
		return
	}
	instance := r.Header.Get(HeaderInstance)
	if s.revoked[instance] {
		refuse(w, http.StatusForbidden, CodeRevoked)
		return
	}
	now := s.now()
	pub, known := s.store.key(instance, now)
	if !known {
		sent, ok := decodeKey(r.Header.Get(HeaderKey))
		if !ok || InstanceID(sent) != instance {
			refuse(w, http.StatusUnauthorized, CodeUnknownInstance)
			return
		}
		pub = sent
	}
	unix, err := strconv.ParseInt(r.Header.Get(HeaderTimestamp), 10, 64)
	if err != nil || math.Abs(now.Sub(time.Unix(unix, 0)).Seconds()) > MaxSkew.Seconds() {
		refuse(w, http.StatusUnauthorized, CodeStale)
		return
	}
	sig, err := base64.RawURLEncoding.DecodeString(r.Header.Get(HeaderSignature))
	if err != nil || !ed25519.Verify(pub, signingInput(PathPush, unix, body), sig) {
		refuse(w, http.StatusUnauthorized, CodeBadSignature)
		return
	}
	var req PushRequest
	if err := decodeStrict(strings.NewReader(string(body)), &req); err != nil || req.validate() != nil {
		refuse(w, http.StatusBadRequest, CodeInvalid)
		return
	}
	// Only a push that is signed and well formed makes an instance known.
	if !known && (!s.mayRegister(w, r, now) || !s.register(w, pub, now)) {
		return
	}
	if code, wait := s.admit(now, instance, req); code != "" {
		if code == CodeRateLimited {
			refuseLimited(w, wait)
		} else {
			refuse(w, http.StatusConflict, code)
		}
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
	defer cancel()
	err = s.deliver(ctx, req)
	switch {
	case err == nil:
		s.store.touched(instance, now)
		w.WriteHeader(http.StatusNoContent)
	case errors.Is(err, push.ErrDeviceUnregistered), errors.Is(err, push.ErrAPNSUnregistered):
		refuse(w, http.StatusGone, CodeUnregistered)
	case errors.Is(err, ErrUnsupported):
		refuse(w, http.StatusNotImplemented, CodeUnsupported)
	case errors.Is(err, push.ErrProviderUnavailable):
		s.log.Warn("provider unavailable", "instance", instance, "kind", string(req.Kind), "err", safeError(err))
		refuse(w, http.StatusServiceUnavailable, CodeProviderUnavailable)
	default:
		s.log.Warn("delivery failed", "instance", instance, "kind", string(req.Kind), "err", safeError(err))
		refuse(w, http.StatusBadGateway, CodeProviderError)
	}
}

func (s *Server) deliver(ctx context.Context, req PushRequest) error {
	switch req.Kind {
	case KindAlert:
		return s.provider.SendFCM(ctx, alertMessage(req))
	case KindRefresh:
		return s.provider.SendFCM(ctx, refreshMessage(req))
	default:
		return s.provider.SendWidgetKit(ctx, req.Token)
	}
}

// admit refuses a replayed request and spends one push from the instance's
// and the device token's allowances, then remembers the request.
func (s *Server) admit(now time.Time, instance string, req PushRequest) (string, time.Duration) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.sweep(now)
	key := instance + "/" + req.ID
	if _, seen := s.seen[key]; seen {
		return CodeReplayed, 0
	}
	if ok, wait := bucketFor(s.instances, instance).take(now, s.limits.InstancePerMinute/60, s.limits.InstanceBurst); !ok {
		return CodeRateLimited, wait
	}
	if ok, wait := bucketFor(s.tokens, sha256.Sum256([]byte(req.Token))).take(now, s.limits.TokenPerMinute/60, s.limits.TokenBurst); !ok {
		return CodeRateLimited, wait
	}
	// Only an admitted request is remembered: a refused one was never
	// delivered and may be sent again, and refusals cost no memory.
	s.seen[key] = now.Add(2 * MaxSkew)
	return "", 0
}

func (s *Server) take(now time.Time, pick func() *bucket, perSecond, burst float64) (bool, time.Duration) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.sweep(now)
	return pick().take(now, perSecond, burst)
}

// sweep forgets, once a minute, replay ids past their window and buckets
// that have refilled, so memory follows recent traffic only; once an hour
// it forgets idle instances and saves when pushes were delivered.
func (s *Server) sweep(now time.Time) {
	if now.Sub(s.lastSweep) < time.Minute {
		return
	}
	s.lastSweep = now
	for key, until := range s.seen {
		if now.After(until) {
			delete(s.seen, key)
		}
	}
	forgetFull(s.instances, now, s.limits.InstancePerMinute/60, s.limits.InstanceBurst)
	forgetFull(s.tokens, now, s.limits.TokenPerMinute/60, s.limits.TokenBurst)
	forgetFull(s.addrs, now, s.limits.RegisterPerHour/3600, s.limits.RegisterPerHour)
	if now.Sub(s.lastSave) >= time.Hour {
		s.lastSave = now
		if err := s.store.maintain(now); err != nil {
			s.log.Error("instance store not saved", "err", err)
		}
	}
}

func bucketFor[K comparable](m map[K]*bucket, key K) *bucket {
	b, ok := m[key]
	if !ok {
		b = &bucket{}
		m[key] = b
	}
	return b
}

func forgetFull[K comparable](m map[K]*bucket, now time.Time, perSecond, burst float64) {
	for key, b := range m {
		if b.full(now, perSecond, burst) {
			delete(m, key)
		}
	}
}

// clientAddr is who a registration counts against: the IPv4 address, or
// the /64 of an IPv6 one, since a single host usually holds a whole /64.
func (s *Server) clientAddr(r *http.Request) string {
	addr := ""
	if s.ipHeader != "" {
		addr = strings.TrimSpace(r.Header.Get(s.ipHeader))
	}
	if addr == "" {
		host, _, err := net.SplitHostPort(r.RemoteAddr)
		if err != nil {
			host = r.RemoteAddr
		}
		addr = host
	}
	ip := net.ParseIP(addr)
	if ip == nil || ip.To4() != nil {
		return addr
	}
	return ip.Mask(net.CIDRMask(64, 128)).String() + "/64"
}

var errInvalid = errors.New("pushrelay: invalid push request")

func (r PushRequest) validate() error {
	if !isOpaque(r.ID, 16, 64) || !isToken(r.Token) {
		return errInvalid
	}
	switch r.Kind {
	case KindAlert, KindRefresh:
		if r.Platform != "android" && r.Platform != "ios" {
			return errInvalid
		}
	case KindWidgetKit:
		if r.Platform != "ios" {
			return errInvalid
		}
	default:
		return errInvalid
	}
	if _, ok := placeholders[r.Lang]; r.Lang != "" && !ok {
		return errInvalid
	}
	if r.Ciphertext != "" {
		if r.Kind != KindAlert || len(r.Ciphertext) > MaxCiphertext {
			return errInvalid
		}
		if _, err := base64.StdEncoding.DecodeString(r.Ciphertext); err != nil {
			return errInvalid
		}
	}
	if r.Collapse != "" && !isOpaque(r.Collapse, 1, 64) {
		return errInvalid
	}
	return nil
}

// isOpaque accepts base64url-style ids.
func isOpaque(s string, min, max int) bool {
	if len(s) < min || len(s) > max {
		return false
	}
	for _, c := range s {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
			return false
		}
	}
	return true
}

// isToken accepts FCM registration tokens and hex APNs tokens, and nothing
// that could change the APNs request path.
func isToken(s string) bool {
	if len(s) == 0 || len(s) > 4096 {
		return false
	}
	for _, c := range s {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '_' || c == ':' || c == '.') {
			return false
		}
	}
	return true
}

func decodeStrict(r io.Reader, v any) error {
	dec := json.NewDecoder(r)
	dec.DisallowUnknownFields()
	return dec.Decode(v)
}

func refuse(w http.ResponseWriter, status int, code string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(errorBody{Error: code})
}

func refuseLimited(w http.ResponseWriter, wait time.Duration) {
	w.Header().Set("Retry-After", strconv.Itoa(int(math.Ceil(wait.Seconds()))))
	refuse(w, http.StatusTooManyRequests, CodeRateLimited)
}

// safeError is an error's text without a request URL: an APNs URL ends in
// the device token, and the relay never logs one.
func safeError(err error) string {
	var urlErr *url.Error
	if errors.As(err, &urlErr) {
		return urlErr.Op + " request failed: " + urlErr.Err.Error()
	}
	return err.Error()
}
