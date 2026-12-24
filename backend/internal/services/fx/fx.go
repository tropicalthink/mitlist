// Package fx provides opt-in, cached, fail-soft live exchange-rate suggestions
// for multi-currency expenses. It is advisory only — the data model and balance
// math (normalizeBaseAmount / buildSplits) are untouched; the endpoint merely
// prefills the FX-rate field in the add-expense form.
//
// When FX_RATE_API_URL is empty (the default) the feature is disabled and the
// endpoint reports "unavailable" without making any outbound call.
package fx

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"regexp"
	"sort"
	"sync"
	"time"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// validCurrency matches 3-letter ISO-4217-ish currency codes (uppercase A–Z only).
var validCurrency = regexp.MustCompile(`^[A-Z]{3}$`)

// Provider is the interface satisfied by any FX-rate data source.
// FetchRate returns (rate, available, error). When available is false the
// caller treats the result as "no data"; err then says why the request
// failed (unreachable, refused, unreadable), and is nil when the response
// simply carried no rate for the pair.
type Provider interface {
	// FetchRate returns the rate on day (YYYY-MM-DD), or the latest rate
	// when day is empty.
	FetchRate(ctx context.Context, from, to, day string) (float64, bool, error)
}

// frankfurterProvider fetches from a Frankfurter-compatible endpoint
// (https://api.frankfurter.dev/v1 or a compatible self-hosted mirror). The
// base URL is the one /latest and /YYYY-MM-DD hang off.
type frankfurterProvider struct {
	baseURL string
	apiKey  string
	client  *http.Client
}

// frankfurterResponse is the minimal subset of Frankfurter's JSON response that
// we need: {"rates":{"EUR":0.92,...}}.
type frankfurterResponse struct {
	Rates map[string]float64 `json:"rates"`
}

// NewFrankfurterProvider builds a provider pointed at baseURL.
// apiKey is forwarded as a Bearer token when non-empty; Frankfurter itself does
// not require one, but a self-hosted mirror may.
func NewFrankfurterProvider(baseURL, apiKey string) Provider {
	return &frankfurterProvider{
		baseURL: baseURL,
		apiKey:  apiKey,
		// Match the push-service timeout convention (push.go:50).
		client: &http.Client{Timeout: 10 * time.Second},
	}
}

// FetchRate fetches the exchange rate from → to on day, or the latest one.
func (p *frankfurterProvider) FetchRate(ctx context.Context, from, to, day string) (float64, bool, error) {
	if day == "" {
		day = "latest"
	}
	url := fmt.Sprintf("%s/%s?from=%s&to=%s", p.baseURL, day, from, to)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return 0, false, err
	}
	if p.apiKey != "" {
		req.Header.Set("Authorization", "Bearer "+p.apiKey)
	}
	req.Header.Set("Accept", "application/json")

	resp, err := p.client.Do(req)
	if err != nil {
		return 0, false, err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return 0, false, watch.As(watch.HTTPKind(resp.StatusCode), fmt.Errorf("GET %s: %s", url, resp.Status))
	}

	var body frankfurterResponse
	if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
		return 0, false, fmt.Errorf("GET %s: unreadable response: %w", url, err)
	}

	rate, ok := body.Rates[to]
	if !ok || rate <= 0 {
		return 0, false, nil
	}
	return rate, true, nil
}

type cachedRate struct {
	rate      float64
	expiresAt time.Time
}

// maxCachedRates bounds the cache: every expense day and currency pair asked
// for is a key of its own, and a long-running server would otherwise keep
// every one it was ever asked.
const maxCachedRates = 2048

// RateService wraps the provider with a small in-process cache and
// feature-flag gating.
type RateService struct {
	provider Provider
	enabled  bool
	mu       sync.RWMutex
	cache    map[string]cachedRate
}

// NewRateService constructs the service.
// provider may be nil when enabled is false (disabled path never calls it).
func NewRateService(provider Provider, enabled bool) *RateService {
	return &RateService{
		provider: provider,
		enabled:  enabled,
		cache:    make(map[string]cachedRate),
	}
}

// CheckProvider asks the feed for EUR→USD, a pair every Frankfurter-compatible
// feed serves, and returns why it could not answer. Requests degrade to
// "unavailable" without a word, so a wrong FX_RATE_API_URL is otherwise
// invisible.
func (s *RateService) CheckProvider(ctx context.Context) error {
	if !s.enabled {
		return nil
	}
	_, available, err := s.provider.FetchRate(ctx, "EUR", "USD", "")
	if err != nil {
		return err
	}
	if !available {
		return errors.New("the response carries no EUR to USD rate")
	}
	return nil
}

// Watch has the feed looked at a few times a day.
func (s *RateService) Watch() {
	if s.enabled {
		watch.Here().InUse(watch.FXRates, 6*time.Hour, s.CheckProvider)
	}
}

// GetRate returns the exchange rate from → to on the UTC day of on; a day
// after today reads today's rate.
// Returns (rate, true, nil) on a hit, (0, false, nil) when unavailable or
// disabled, and (0, false, err) only for non-recoverable provider errors
// (callers must still degrade gracefully).
func (s *RateService) GetRate(ctx context.Context, from, to string, on time.Time) (float64, bool, error) {
	// Feature disabled — no outbound call ever.
	if !s.enabled {
		return 0, false, nil
	}

	// Input validation: only 3-letter uppercase codes accepted.
	if !validCurrency.MatchString(from) || !validCurrency.MatchString(to) {
		return 0, false, nil
	}

	// Same currency: trivial.
	if from == to {
		return 1, true, nil
	}

	// Daily cache key: fx:rate:<FROM>:<TO>:<YYYY-MM-DD>
	day := on.UTC().Format(time.DateOnly)
	asked := day
	if today := time.Now().UTC().Format(time.DateOnly); day >= today {
		day, asked = today, ""
	}
	cacheKey := fmt.Sprintf("fx:rate:%s:%s:%s", from, to, day)

	s.mu.RLock()
	cached, ok := s.cache[cacheKey]
	s.mu.RUnlock()
	if ok && cached.expiresAt.After(time.Now()) && cached.rate > 0 {
		return cached.rate, true, nil
	}

	// Provider fetch.
	rate, available, err := s.provider.FetchRate(ctx, from, to, asked)
	watch.Note(watch.FXRates, err)
	if err != nil || !available || rate <= 0 {
		return 0, false, nil // fail-soft
	}

	s.mu.Lock()
	if len(s.cache) >= maxCachedRates {
		s.evictLocked()
	}
	s.cache[cacheKey] = cachedRate{rate: rate, expiresAt: time.Now().Add(24 * time.Hour)}
	s.mu.Unlock()

	return rate, true, nil
}

// evictLocked makes room in a full cache: expired rates go first, and if
// none had, the ones closest to expiring, down to three quarters full.
func (s *RateService) evictLocked() {
	now := time.Now()
	for key, c := range s.cache {
		if !c.expiresAt.After(now) {
			delete(s.cache, key)
		}
	}
	if len(s.cache) < maxCachedRates {
		return
	}
	keys := make([]string, 0, len(s.cache))
	for key := range s.cache {
		keys = append(keys, key)
	}
	sort.Slice(keys, func(i, j int) bool { return s.cache[keys[i]].expiresAt.Before(s.cache[keys[j]].expiresAt) })
	for _, key := range keys[:len(keys)-maxCachedRates*3/4] {
		delete(s.cache, key)
	}
}
