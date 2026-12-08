// Package recurringschedule works out when a recurring expense falls due.
package recurringschedule

import (
	"fmt"
	"strings"
	"time"

	"github.com/robfig/cron/v3"
)

// Next returns the due date after due. Monthly, quarterly and yearly rules
// land on anchorDay, or on the last day of a month too short for it.
func Next(frequency string, due time.Time, anchorDay int) (time.Time, error) {
	switch strings.ToLower(strings.TrimSpace(frequency)) {
	case "daily":
		return due.AddDate(0, 0, 1), nil
	case "weekly":
		return due.AddDate(0, 0, 7), nil
	case "biweekly":
		return due.AddDate(0, 0, 14), nil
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

// addMonths moves t forward by months onto day, or onto the last day of a
// month too short for it, keeping the time of day.
func addMonths(t time.Time, months, day int) time.Time {
	y, m, _ := t.Date()
	hour, minute, sec := t.Clock()
	lastDay := time.Date(y, m+time.Month(months)+1, 0, 0, 0, 0, 0, t.Location()).Day()
	return time.Date(y, m+time.Month(months), min(day, lastDay), hour, minute, sec, t.Nanosecond(), t.Location())
}
