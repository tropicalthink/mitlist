package recurringschedule

import (
	"testing"
	"time"
)

// Every rule walked through five years in zones that change their clocks at
// midnight, at two and by half an hour: each bill falls due once per period,
// on its day or a short month's last, never twice and never not at all.
func TestEveryPeriodHasOneBill(t *testing.T) {
	for _, name := range []string{"UTC", "Europe/Amsterdam", "America/New_York", "America/Santiago", "Atlantic/Azores", "Africa/Cairo",
		"Asia/Beirut", "Australia/Lord_Howe", "Pacific/Apia", "Asia/Kolkata"} {
		loc, err := time.LoadLocation(name)
		if err != nil {
			t.Fatal(err)
		}
		for _, hour := range []int{0, 2, 9, 23} {
			for _, start := range []int{1, 28, 29, 30, 31} {
				for frequency, months := range map[string]int{"monthly": 1, "quarterly": 3, "yearly": 12} {
					first := time.Date(2027, time.January, start, hour, 30, 0, 0, loc)
					due := first
					for i := 1; i <= 60/months; i++ {
						next, err := Next(frequency, due, start)
						if err != nil {
							t.Fatal(err)
						}
						month := time.Date(2027, time.January+time.Month(i*months), 1, 12, 0, 0, 0, time.UTC)
						last := month.AddDate(0, 1, -1).Day()
						if next.Year() != month.Year() || next.Month() != month.Month() || next.Day() != min(start, last) {
							t.Fatalf("%s %s from the %d: %s after %s", name, frequency, start, next, due)
						}
						due = next
					}
				}
			}
			for frequency, days := range map[string]int{"daily": 1, "weekly": 7, "biweekly": 14} {
				due := time.Date(2027, time.January, 1, hour, 30, 0, 0, loc)
				day := time.Date(2027, time.January, 1, 0, 0, 0, 0, time.UTC)
				for i := 0; i < 1800/days; i++ {
					next, err := Next(frequency, due, 1)
					if err != nil {
						t.Fatal(err)
					}
					day = day.AddDate(0, 0, days)
					if got := next.Format(time.DateOnly); got != day.Format(time.DateOnly) {
						t.Fatalf("%s %s: %s after %s, want %s", name, frequency, next, due, day.Format(time.DateOnly))
					}
					due = next
				}
			}
		}
	}
}

// 29 February comes back in a leap year.
func TestALeapDayBillReturnsToItsDay(t *testing.T) {
	due := time.Date(2028, time.February, 29, 9, 0, 0, 0, time.UTC)
	for _, want := range []string{"2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"} {
		next, err := Next("yearly", due, 29)
		if err != nil || next.Format(time.DateOnly) != want {
			t.Fatalf("after %s: %s %v, want %s", due, next, err, want)
		}
		due = next
	}
}

// A household whose zone changes under a rule (it follows its members'
// phones) reads the 1st at midnight as the evening before. The bill after it
// is a month on, not the day after, and none is left out.
func TestABillSeenFromAnotherZoneIsStillOneAMonth(t *testing.T) {
	ams, _ := time.LoadLocation("Europe/Amsterdam")
	ny, _ := time.LoadLocation("America/New_York")
	tokyo, _ := time.LoadLocation("Asia/Tokyo")
	for _, c := range []struct {
		due    time.Time
		anchor int
		want   string
	}{
		{time.Date(2027, time.February, 1, 0, 0, 0, 0, ams).In(ny), 1, "2027-03-01"},
		{time.Date(2027, time.January, 1, 0, 0, 0, 0, ams).In(ny), 1, "2027-02-01"},
		{time.Date(2027, time.January, 31, 23, 0, 0, 0, ams).In(tokyo), 31, "2027-02-28"},
		{time.Date(2027, time.February, 28, 23, 0, 0, 0, ams).In(tokyo), 30, "2027-03-30"},
		{time.Date(2027, time.March, 15, 0, 0, 0, 0, ams).In(ny), 15, "2027-04-15"},
	} {
		next, err := Next("monthly", c.due, c.anchor)
		if err != nil {
			t.Fatal(err)
		}
		if got := next.Format(time.DateOnly); got != c.want {
			t.Errorf("after %s on the %d: %s, want %s", c.due, c.anchor, got, c.want)
		}
	}
}
