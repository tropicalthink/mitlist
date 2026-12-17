package householdtime

import (
	"testing"
	"time"
)

func TestQuietIsTheHouseholdsNight(t *testing.T) {
	berlin := Location("Europe/Berlin")
	cases := []struct {
		hour, minute int
		quiet        bool
	}{
		{21, 59, false},
		{22, 0, true},
		{23, 30, true},
		{0, 0, true},
		{6, 59, true},
		{7, 0, false},
		{12, 0, false},
	}
	for _, c := range cases {
		at := time.Date(2027, time.March, 3, c.hour, c.minute, 0, 0, berlin)
		if got := Quiet(at); got != c.quiet {
			t.Errorf("Quiet(%s) = %v, want %v", at.Format("15:04"), got, c.quiet)
		}
	}
}

func TestQuietEndIsThatNightsMorning(t *testing.T) {
	ny := Location("America/New_York")
	evening := time.Date(2027, time.March, 3, 23, 10, 0, 0, ny)
	if got, want := QuietEnd(evening), time.Date(2027, time.March, 4, 7, 0, 0, 0, ny); !got.Equal(want) {
		t.Errorf("QuietEnd(23:10) = %s, want %s", got, want)
	}
	early := time.Date(2027, time.March, 4, 3, 0, 0, 0, ny)
	if got, want := QuietEnd(early), time.Date(2027, time.March, 4, 7, 0, 0, 0, ny); !got.Equal(want) {
		t.Errorf("QuietEnd(03:00) = %s, want %s", got, want)
	}
}

// A repeating bill stored at the household's midnight reaches it at nine
// that morning; news dated later in the day keeps its own time.
func TestMorningOf(t *testing.T) {
	tokyo := Location("Asia/Tokyo")
	midnight := time.Date(2027, time.May, 1, 0, 0, 0, 0, tokyo)
	if got, want := MorningOf(midnight), time.Date(2027, time.May, 1, MorningHour, 0, 0, 0, tokyo); !got.Equal(want) {
		t.Errorf("MorningOf(00:00) = %s, want %s", got, want)
	}
	afternoon := time.Date(2027, time.May, 1, 15, 0, 0, 0, tokyo)
	if got := MorningOf(afternoon); !got.Equal(afternoon) {
		t.Errorf("MorningOf(15:00) = %s, want it unchanged", got)
	}
	night := time.Date(2027, time.May, 31, 22, 30, 0, 0, tokyo)
	if got, want := MorningOf(night), time.Date(2027, time.June, 1, MorningHour, 0, 0, 0, tokyo); !got.Equal(want) {
		t.Errorf("MorningOf(22:30) = %s, want the next morning %s", got, want)
	}
}
