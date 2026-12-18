package householdtime

import "time"

// A household's day as its notifications see it. Scheduled news (the day's
// chores, the weekly summary, a repeating bill) reaches the household at
// MorningHour; nothing automatic is pushed in its night, from QuietFrom until
// QuietUntil. Every time here is in the household's zone.
const (
	MorningHour = 9
	QuietFrom   = 22
	QuietUntil  = 7
)

// Quiet reports whether t falls in the household's night.
func Quiet(t time.Time) bool {
	return t.Hour() >= QuietFrom || t.Hour() < QuietUntil
}

// QuietEnd is the morning that ends the night t falls in.
func QuietEnd(t time.Time) time.Time {
	day := t.Day()
	if t.Hour() >= QuietFrom {
		day++
	}
	return time.Date(t.Year(), t.Month(), day, QuietUntil, 0, 0, 0, t.Location())
}

// MorningOf is when news dated t reaches the household: MorningHour on t's
// day, or t itself when that is later, except in the quiet hours: news
// dated QuietFrom or later waits for the next day's MorningHour.
func MorningOf(t time.Time) time.Time {
	morning := time.Date(t.Year(), t.Month(), t.Day(), MorningHour, 0, 0, 0, t.Location())
	if t.Hour() >= QuietFrom {
		return morning.AddDate(0, 0, 1)
	}
	if t.After(morning) {
		return t
	}
	return morning
}
