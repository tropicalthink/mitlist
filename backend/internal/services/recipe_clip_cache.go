package services

import (
	"context"
	"net/url"
	"strings"
	"sync"
	"time"
)

// RecipeClipCache keeps recent link imports in memory, keyed by the link a
// person pasted and by the page it landed on, so a second import of the
// same recipe (a re-import, a housemate pasting the same link) answers at
// once without fetching the page again. Imports of one link that arrive
// together share one fetch. Failures are not kept.
type RecipeClipCache struct {
	ttl time.Duration
	max int
	now func() time.Time

	mu       sync.Mutex
	entries  map[string]clipCacheEntry
	inflight map[string]*clipCall
}

type clipCacheEntry struct {
	clip    RecipeClipResponse
	expires time.Time
}

type clipCall struct {
	done chan struct{}
	clip *RecipeClipResponse
	err  error
}

// NewRecipeClipCache keeps up to max imports for ttl each.
func NewRecipeClipCache(ttl time.Duration, max int) *RecipeClipCache {
	return &RecipeClipCache{
		ttl:      ttl,
		max:      max,
		now:      time.Now,
		entries:  map[string]clipCacheEntry{},
		inflight: map[string]*clipCall{},
	}
}

// Clip answers from the cache, or runs fetch once for every caller asking
// for the same link at the same time and keeps a successful answer.
func (c *RecipeClipCache) Clip(ctx context.Context, rawURL string, fetch func(context.Context, string) (*RecipeClipResponse, error)) (*RecipeClipResponse, error) {
	if c == nil {
		return fetch(ctx, rawURL)
	}
	key := clipCacheKey(rawURL)
	c.mu.Lock()
	if e, ok := c.entries[key]; ok && c.now().Before(e.expires) {
		c.mu.Unlock()
		clip := e.clip
		return &clip, nil
	}
	if call, ok := c.inflight[key]; ok {
		c.mu.Unlock()
		select {
		case <-call.done:
			if call.err != nil {
				return nil, call.err
			}
			clip := *call.clip
			return &clip, nil
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
	call := &clipCall{done: make(chan struct{})}
	c.inflight[key] = call
	c.mu.Unlock()

	call.clip, call.err = fetch(ctx, rawURL)

	c.mu.Lock()
	delete(c.inflight, key)
	if call.err == nil && call.clip != nil {
		c.put(key, *call.clip)
		if landed := clipCacheKey(call.clip.SourceURL); landed != "" && landed != key {
			c.put(landed, *call.clip)
		}
	}
	c.mu.Unlock()
	close(call.done)

	if call.err != nil {
		return nil, call.err
	}
	clip := *call.clip
	return &clip, nil
}

// put stores one answer; at capacity it first drops expired entries, then
// the one closest to expiring. Callers hold c.mu.
func (c *RecipeClipCache) put(key string, clip RecipeClipResponse) {
	now := c.now()
	if _, ok := c.entries[key]; !ok && len(c.entries) >= c.max {
		oldestKey, oldest := "", time.Time{}
		for k, e := range c.entries {
			if !now.Before(e.expires) {
				delete(c.entries, k)
				continue
			}
			if oldestKey == "" || e.expires.Before(oldest) {
				oldestKey, oldest = k, e.expires
			}
		}
		if len(c.entries) >= c.max && oldestKey != "" {
			delete(c.entries, oldestKey)
		}
	}
	c.entries[key] = clipCacheEntry{clip: clip, expires: now.Add(c.ttl)}
}

// clipCacheKey is a link without what does not change the page: the scheme
// and host's case, the fragment, a trailing slash and tracking parameters.
func clipCacheKey(rawURL string) string {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil || u.Host == "" {
		return strings.TrimSpace(rawURL)
	}
	u.Scheme = strings.ToLower(u.Scheme)
	u.Host = strings.ToLower(strings.TrimPrefix(strings.ToLower(u.Host), "www."))
	u.Fragment = ""
	u.Path = strings.TrimRight(u.Path, "/")
	q := u.Query()
	for k := range q {
		lk := strings.ToLower(k)
		if strings.HasPrefix(lk, "utm_") || lk == "fbclid" || lk == "gclid" || lk == "igshid" || lk == "mc_cid" || lk == "mc_eid" || lk == "ref" {
			q.Del(k)
		}
	}
	u.RawQuery = q.Encode()
	return u.String()
}
