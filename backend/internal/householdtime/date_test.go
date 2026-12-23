package householdtime

import (
	"testing"
	"time"
)

// Every day of ten years in every kind of zone: the midnight asked for is on
// the day asked for, and no later than any other moment of it.
func TestEveryDayHasAStart(t *testing.T) {
	for _, zone := range []string{"UTC", "Europe/Berlin", "America/Santiago", "America/Havana", "Atlantic/Azores", "Africa/Cairo",
		"Asia/Beirut", "America/Nuuk", "Australia/Lord_Howe", "Pacific/Apia", "Asia/Kathmandu", "America/Asuncion"} {
		loc := Location(zone)
		at := time.Date(2020, 1, 1, 12, 0, 0, 0, loc)
		for i := 0; i < 3653; i++ {
			noon := time.Date(2020, 1, 1+i, 12, 0, 0, 0, loc)
			start := Midnight(at, i)
			if start.Format(time.DateOnly) != noon.Format(time.DateOnly) {
				t.Fatalf("%s: day %d starts at %s, on %s", zone, i, start, noon.Format(time.DateOnly))
			}
			if before := start.Add(-time.Second); before.Format(time.DateOnly) == start.Format(time.DateOnly) {
				t.Fatalf("%s: %s is not the start of its day", zone, start)
			}
			if late := AddDays(at.Add(-9*time.Hour-30*time.Minute), i); late.Format(time.DateOnly) != noon.Format(time.DateOnly) {
				t.Fatalf("%s: 2:30 on day %d is %s", zone, i, late)
			}
		}
	}
}
