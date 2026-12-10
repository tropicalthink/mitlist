package pushrelay

import "time"

// Limits caps what one instance, one device token and one address can do.
type Limits struct {
	// Pushes per minute an instance may send on average, and the burst it
	// may send at once.
	InstancePerMinute float64
	InstanceBurst     float64
	// The same for one device token, whichever instance sends to it.
	TokenPerMinute float64
	TokenBurst     float64
	// Registrations per hour from one client address.
	RegisterPerHour float64
	// MaxInstances refuses new instances past this many (0: no cap).
	MaxInstances int
	// An instance is forgotten InstanceIdle after the last push a provider
	// accepted from it, or UnusedInstanceIdle after registering if it never
	// delivered one (0: never). Its server registers again on its next push.
	InstanceIdle       time.Duration
	UnusedInstanceIdle time.Duration
}

// DefaultLimits suit a self-host of a few hundred people: an instance may
// burst 300 pushes and keep up 600 a minute; one phone gets at most 30 at
// once and 20 a minute after that.
func DefaultLimits() Limits {
	return Limits{
		InstancePerMinute:  600,
		InstanceBurst:      300,
		TokenPerMinute:     20,
		TokenBurst:         30,
		RegisterPerHour:    20,
		MaxInstances:       100000,
		InstanceIdle:       90 * 24 * time.Hour,
		UnusedInstanceIdle: 24 * time.Hour,
	}
}

// bucket is a token bucket that starts full.
type bucket struct {
	tokens float64
	last   time.Time
}

// take spends one token if there is one. Otherwise it reports how long
// until there will be.
func (b *bucket) take(now time.Time, perSecond, burst float64) (bool, time.Duration) {
	if b.last.IsZero() {
		b.tokens = burst
	} else if elapsed := now.Sub(b.last).Seconds(); elapsed > 0 {
		b.tokens += elapsed * perSecond
		if b.tokens > burst {
			b.tokens = burst
		}
	}
	b.last = now
	if b.tokens >= 1 {
		b.tokens--
		return true, 0
	}
	if perSecond <= 0 {
		return false, time.Hour
	}
	wait := time.Duration((1 - b.tokens) / perSecond * float64(time.Second))
	return false, wait
}

// full reports whether the bucket would be full at now, so forgetting it
// changes nothing.
func (b *bucket) full(now time.Time, perSecond, burst float64) bool {
	return b.tokens+now.Sub(b.last).Seconds()*perSecond >= burst
}
