package choreschedule

import (
	"time"

	"github.com/mitlist-app/mitlist/internal/householdtime"
)

const (
	FrequencyNone     = "none"
	FrequencyManual   = "manual"
	FrequencyHourly   = "hourly"
	FrequencyDaily    = "daily"
	FrequencyWeekly   = "weekly"
	FrequencyMonthly  = "monthly"
	FrequencyYearly   = "yearly"
	FrequencyAdaptive = "adaptive"
)

// NormalizeFrequency maps empty and legacy manual values to a stable schedule key.
func NormalizeFrequency(frequency string) string {
	switch frequency {
	case FrequencyManual:
		return FrequencyNone
	case FrequencyHourly, FrequencyDaily, FrequencyWeekly, FrequencyMonthly, FrequencyYearly, FrequencyAdaptive, FrequencyNone:
		return frequency
	default:
		return FrequencyNone
	}
}

func IsScheduled(frequency string) bool {
	return NormalizeFrequency(frequency) != FrequencyNone
}

func NormalizeRotationType(rotationType, frequency string) string {
	if !IsScheduled(frequency) {
		return "manual"
	}
	if rotationType == "" || rotationType == "none" || rotationType == "manual" {
		return "schedule"
	}
	return rotationType
}

// NextDue returns the next due date for a scheduled chore. Manual chores have no due date.
type Rule struct {
	Frequency      string
	Interval       int
	PeriodConfig   []string
	StartDate      *time.Time
	TrackDateOnly  bool
	Rollover       bool
	AverageSpacing *time.Duration
}

func NextDue(from time.Time, frequency string) *time.Time {
	return NextDueForRule(from, Rule{Frequency: frequency, Interval: 1})
}

func NextDueForRule(from time.Time, rule Rule) *time.Time {
	interval := rule.Interval
	if interval <= 0 {
		interval = 1
	}
	base := from
	if rule.StartDate != nil && from.Before(*rule.StartDate) {
		// The start is stored as an instant; its day and weekday are the
		// household's, whose zone from carries.
		base = rule.StartDate.In(from.Location())
	}

	var due time.Time
	switch NormalizeFrequency(rule.Frequency) {
	case FrequencyHourly:
		due = base.Add(time.Duration(interval) * time.Hour)
	case FrequencyDaily:
		due = householdtime.AddDays(base, interval)
	case FrequencyWeekly:
		due = nextWeeklyDue(base, interval, rule.PeriodConfig)
	case FrequencyMonthly:
		due = addMonths(base, interval, anchorDay(base, rule.StartDate))
	case FrequencyYearly:
		due = addMonths(base, 12*interval, anchorDay(base, rule.StartDate))
	case FrequencyAdaptive:
		if rule.AverageSpacing == nil || *rule.AverageSpacing <= 0 {
			return nil
		}
		due = base.Add(*rule.AverageSpacing)
	default:
		return nil
	}
	if rule.TrackDateOnly {
		due = householdtime.Midnight(due, 0)
	}
	if rule.Rollover {
		now := time.Now().UTC()
		if months := monthsPerPeriod(rule.Frequency); months > 0 {
			// Counted from where the schedule started, so a chore due on the
			// 31st stays on each month's last day instead of sliding to the
			// 28th after February.
			anchor := base
			if rule.TrackDateOnly {
				anchor = householdtime.Midnight(base, 0)
			}
			day := anchorDay(base, rule.StartDate)
			for k := 2; due.Before(now); k++ {
				due = addMonths(anchor, k*months*interval, day)
			}
			return &due
		}
		for due.Before(now) {
			next := NextDueForRule(due, Rule{
				Frequency:      rule.Frequency,
				Interval:       interval,
				PeriodConfig:   rule.PeriodConfig,
				TrackDateOnly:  rule.TrackDateOnly,
				AverageSpacing: rule.AverageSpacing,
			})
			if next == nil || !next.After(due) {
				break
			}
			due = *next
		}
	}
	return &due
}

func monthsPerPeriod(frequency string) int {
	switch NormalizeFrequency(frequency) {
	case FrequencyMonthly:
		return 1
	case FrequencyYearly:
		return 12
	}
	return 0
}

// nextWeeklyDue returns the next chosen weekday after from: a later one in
// from's week (weeks start on Monday), or else the first one in the week
// interval weeks after it, so "every 2 weeks on Monday" skips the week
// between.
func nextWeeklyDue(from time.Time, interval int, days []string) time.Time {
	allowed := map[time.Weekday]bool{}
	for _, day := range days {
		switch day {
		case "sunday":
			allowed[time.Sunday] = true
		case "monday":
			allowed[time.Monday] = true
		case "tuesday":
			allowed[time.Tuesday] = true
		case "wednesday":
			allowed[time.Wednesday] = true
		case "thursday":
			allowed[time.Thursday] = true
		case "friday":
			allowed[time.Friday] = true
		case "saturday":
			allowed[time.Saturday] = true
		}
	}
	if len(allowed) == 0 {
		return householdtime.AddDays(from, 7*interval)
	}
	sinceMonday := (int(from.Weekday()) + 6) % 7
	for i := 1; sinceMonday+i < 7; i++ {
		if candidate := householdtime.AddDays(from, i); allowed[candidate.Weekday()] {
			return candidate
		}
	}
	weekStart := householdtime.AddDays(from, 7*interval-sinceMonday)
	for i := 0; ; i++ {
		if candidate := householdtime.AddDays(weekStart, i); allowed[candidate.Weekday()] {
			return candidate
		}
	}
}

// addMonths moves t by months onto day, or the month's last day when it is
// shorter: Oct 31 + 1 month is Nov 30, where AddDate gives Dec 1 and the
// chore skips November.
func addMonths(t time.Time, months, day int) time.Time {
	first := time.Date(t.Year(), t.Month()+time.Month(months), 1, 0, 0, 0, 0, time.UTC)
	if last := daysIn(first.Year(), first.Month()); day > last {
		day = last
	}
	return householdtime.Date(first.Year(), first.Month(), day, t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), t.Location())
}

// anchorDay is the day of the month a monthly or yearly chore falls on:
// base's, or the start date's when base is a short month's last day that
// stood in for it (Nov 30 for a chore started on the 31st), so the next
// month returns to the 31st.
func anchorDay(base time.Time, start *time.Time) int {
	day := base.Day()
	if start != nil {
		if s := start.In(base.Location()).Day(); s > day && day == daysIn(base.Year(), base.Month()) {
			return s
		}
	}
	return day
}

func daysIn(year int, month time.Month) int {
	return time.Date(year, month+1, 0, 0, 0, 0, 0, time.UTC).Day()
}
