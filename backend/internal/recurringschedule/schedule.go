// Package recurringschedule works out when a recurring expense falls due.
package recurringschedule

import (
	"fmt"
	"strings"
	"time"

	"github.com/robfig/cron/v3"

	"github.com/mitlist-app/mitlist/internal/householdtime"
)

// Next returns the due date after due. Monthly, quarterly and yearly rules
// land on anchorDay, or on the last day of a month too short for it.
func Next(frequency string, due time.Time, anchorDay int) (time.Time, error) {
	switch strings.ToLower(strings.TrimSpace(frequency)) {
	case "daily":
		return householdtime.AddDays(due, 1), nil
	case "weekly":
		return householdtime.AddDays(due, 7), nil
	case "biweekly":
		return householdtime.AddDays(due, 14), nil
	case "monthly":
		return addMonths(due, 1, anchorDay), nil
	case "quarterly":
		return addMonths(due, 3, anchorDay), nil
	case "yearly":
		return addMonths(due, 12, anchorDay), nil
	}
	sched, err := cron.ParseStandard(frequency)
	if err != nil {
		return time.Time{}, fmt.Errorf("frequency %q: %w", frequency, err)
	}
	next := sched.Next(due)
	if next.IsZero() {
		return time.Time{}, fmt.Errorf("frequency %q never falls due again", frequency)
	}
	return next, nil
}

// Valid reports whether frequency is one Next can step: a named period, or a
// cron rule that falls due at most once a day. A bill that repeats every
// minute or hour is a mistake (the hourly job would write a month of copies
// each run), and a rule that never falls due again would stop the bill
// without a word.
func Valid(frequency string) bool {
	switch strings.ToLower(strings.TrimSpace(frequency)) {
	case "daily", "weekly", "biweekly", "monthly", "quarterly", "yearly":
		return true
	}
	sched, err := cron.ParseStandard(frequency)
	if err != nil {
		return false
	}
	// A year of due dates, read in UTC: every gap must be a day or more.
	at := time.Date(2027, time.January, 1, 0, 0, 0, 0, time.UTC)
	prev := sched.Next(at)
	if prev.IsZero() {
		return false
	}
	for i := 0; i < 370; i++ {
		next := sched.Next(prev)
		if next.IsZero() {
			return i > 0
		}
		if next.Sub(prev) < 24*time.Hour {
			return false
		}
		prev = next
	}
	return true
}

// addMonths moves t forward by months onto day, or onto the last day of a
// month too short for it, keeping the time of day.
//
// t is counted for the month whose day it is nearest to: a household whose
// time zone changed reads the 1st at midnight as the evening of the 31st, and
// the month after that is not the next day.
func addMonths(t time.Time, months, day int) time.Time {
	y, m, _ := t.Date()
	hour, minute, sec := t.Clock()
	on := func(month time.Month) time.Time {
		lastDay := time.Date(y, month+1, 0, 0, 0, 0, 0, time.UTC).Day()
		return householdtime.Date(y, month, min(day, lastDay), hour, minute, sec, t.Nanosecond(), t.Location())
	}
	for _, near := range []time.Month{m - 1, m + 1} {
		if on(near).Sub(t).Abs() <= 2*24*time.Hour {
			m = near
			break
		}
	}
	return on(m + time.Month(months))
}
