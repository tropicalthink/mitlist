package choreschedule

import "time"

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
		due = base.AddDate(0, 0, interval)
	case FrequencyWeekly:
		due = nextWeeklyDue(base, interval, rule.PeriodConfig)
	case FrequencyMonthly:
		due = addMonths(base, interval)
	case FrequencyYearly:
		due = addMonths(base, 12*interval)
	case FrequencyAdaptive:
		if rule.AverageSpacing == nil || *rule.AverageSpacing <= 0 {
			return nil
		}
		due = base.Add(*rule.AverageSpacing)
	default:
		return nil
	}
	if rule.TrackDateOnly {
		due = time.Date(due.Year(), due.Month(), due.Day(), 0, 0, 0, 0, due.Location())
	}
	if rule.Rollover {
		now := time.Now().UTC()
		if months := monthsPerPeriod(rule.Frequency); months > 0 {
			// Counted from where the schedule started, so a chore due on the
			// 31st stays on each month's last day instead of sliding to the
			// 28th after February.
			anchor := base
			if rule.TrackDateOnly {
				anchor = time.Date(base.Year(), base.Month(), base.Day(), 0, 0, 0, 0, base.Location())
			}
			for k := 2; due.Before(now); k++ {
				due = addMonths(anchor, k*months*interval)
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

// addMonths moves t by n calendar months and keeps its day, or the month's
// last day when the month is shorter: Jan 31 + 1 month is Feb 28, where
// time.AddDate gives Mar 3 and a monthly chore skipped February.
func addMonths(t time.Time, n int) time.Time {
	y, m, d := t.Date()
	if last := time.Date(y, m+time.Month(n)+1, 0, 0, 0, 0, 0, t.Location()).Day(); d > last {
		d = last
	}
	return time.Date(y, m+time.Month(n), d, t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), t.Location())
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
		return from.AddDate(0, 0, 7*interval)
	}
	sinceMonday := (int(from.Weekday()) + 6) % 7
	for i := 1; sinceMonday+i < 7; i++ {
		if candidate := from.AddDate(0, 0, i); allowed[candidate.Weekday()] {
			return candidate
		}
	}
	weekStart := from.AddDate(0, 0, 7*interval-sinceMonday)
	for i := 0; ; i++ {
		if candidate := weekStart.AddDate(0, 0, i); allowed[candidate.Weekday()] {
			return candidate
		}
	}
}
