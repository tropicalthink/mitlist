package householdtime

import "time"

// Date is time.Date for a household's wall clock. Where the clocks go forward
// at midnight (Chile, the Azores) one day a year has no 0:00, and west of
// Greenwich time.Date answers it with 23:00 of the day before: a chore moved
// to "tomorrow" stayed on today. A time that does not exist is the same time
// after the jump here, so the day is always the one asked for.
func Date(year int, month time.Month, day, hour, min, sec, nsec int, loc *time.Location) time.Time {
	t := time.Date(year, month, day, hour, min, sec, nsec, loc)
	asked := time.Date(year, month, day, hour, min, sec, nsec, time.UTC)
	got := time.Date(t.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), time.UTC)
	if short := asked.Sub(got); short > 0 {
		return t.Add(short)
	}
	return t
}

// Midnight is the start of t's day, days later.
func Midnight(t time.Time, days int) time.Time {
	return Date(t.Year(), t.Month(), t.Day()+days, 0, 0, 0, 0, t.Location())
}

// AddDays is t's time of day, days later.
func AddDays(t time.Time, days int) time.Time {
	return Date(t.Year(), t.Month(), t.Day()+days, t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), t.Location())
}
