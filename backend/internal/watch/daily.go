package watch

import (
	"context"
	"maps"
	"slices"
	"strings"
	"sync"
)

// What happened, by day, for the owner's numbers: the table daily_counts
// (day, what, outcome, count), days in UTC, shared by both servers. Counts
// only, never anything about a person.
//
//	what                                    outcome
//	email_signup_code, email_reset_code,    sent; failed: it never went out;
//	email_upgrade_code, email_notice (must  retried: a try that did not work
//	reach), email_notification, email_tip,  (codes and notices are tried again,
//	email_checkin                           so one mail can have several)
//	push                                    accepted, failed: notifications, one
//	                                        per person, on any of their devices
//	guest_phone, guest_web                  let_in, refused_<reason>
//	signup, guest_upgrade                   begun: a code is owed; proven;
//	                                        without_email: no code was needed
//	signin_password, signin_google,         ok, failed (a wrong password too)
//	signin_apple
//
// Unlike a Gate these count every try, not every person.
type dailyKey struct{ what, outcome string }

// Counts holds what is not in the table yet, a few seconds' worth.
type Counts struct {
	mu   sync.Mutex
	held map[dailyKey]int64
}

var hereCounts = &Counts{}

// Count adds one to today's count of an outcome.
func Count(what, outcome string) { CountN(what, outcome, 1) }

// CountN adds n to today's count of an outcome.
func CountN(what, outcome string, n int64) { hereCounts.add(dailyKey{what, outcome}, n) }

// CountMail counts one mail of a kind that is tried only once.
func CountMail(kind string, err error) {
	if err != nil {
		Count("email_"+kind, "failed")
		return
	}
	Count("email_"+kind, "sent")
}

func (c *Counts) add(k dailyKey, n int64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.held == nil {
		c.held = map[dailyKey]int64{}
	}
	c.held[k] += n
}

// flush adds what is held to the table. What cannot be written is held on to.
func (c *Counts) flush(ctx context.Context, db DB) error {
	c.mu.Lock()
	held := c.held
	c.held = nil
	c.mu.Unlock()
	if len(held) == 0 {
		return nil
	}
	// In one order, so two servers do not wait for each other's rows.
	keys := slices.SortedFunc(maps.Keys(held), func(a, b dailyKey) int {
		return strings.Compare(a.what+" "+a.outcome, b.what+" "+b.outcome)
	})
	var whats, outcomes []string
	var counts []int64
	for _, k := range keys {
		whats, outcomes, counts = append(whats, k.what), append(outcomes, k.outcome), append(counts, held[k])
	}
	_, err := db.Exec(ctx, `
		INSERT INTO daily_counts (day, what, outcome, count)
		SELECT (now() AT TIME ZONE 'UTC')::date, w, o, n FROM unnest($1::text[], $2::text[], $3::bigint[]) AS t(w, o, n)
		ON CONFLICT (day, what, outcome) DO UPDATE SET count = daily_counts.count + EXCLUDED.count`,
		whats, outcomes, counts)
	if err != nil {
		for k, n := range held {
			c.add(k, n)
		}
	}
	return err
}
