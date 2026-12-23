package choreschedule

import (
	"testing"
	"time"
)

// In Chile and the Azores the clock jumps from 0:00 to 1:00, so one
// day a year has no midnight. A daily chore falls on that day all the same,
// and on the day after it.
func TestDailyChoreAcrossADayWithoutMidnight(t *testing.T) {
	for zone, eve := range map[string]string{
		"America/Santiago": "2027-09-04", "Atlantic/Azores": "2027-03-27", "Africa/Cairo": "2027-04-29",
	} {
		loc, err := time.LoadLocation(zone)
		if err != nil {
			t.Fatal(err)
		}
		due, _ := time.ParseInLocation("2006-01-02", eve, loc)
		day := due
		for i := 0; i < 4; i++ {
			next := NextDueForRule(due, Rule{Frequency: FrequencyDaily, Interval: 1, TrackDateOnly: true})
			want := time.Date(day.Year(), day.Month(), day.Day()+i+1, 12, 0, 0, 0, loc)
			if next.Format("2006-01-02") != want.Format("2006-01-02") {
				t.Errorf("%s: after %s comes %s, not %s", zone, due, next, want.Format("2006-01-02"))
				break
			}
			due = *next
		}
	}
}
