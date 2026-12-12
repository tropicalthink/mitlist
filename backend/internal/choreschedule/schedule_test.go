package choreschedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestNextDueForRule(t *testing.T) {
	base := time.Date(2026, 3, 1, 9, 30, 0, 0, time.UTC) // Sunday
	spacing := 36 * time.Hour
	futureStart := time.Date(2026, 4, 10, 7, 15, 0, 0, time.UTC)

	tests := []struct {
		name string
		from time.Time
		rule Rule
		want *time.Time
	}{
		{
			name: "hourly interval 1",
			from: base,
			rule: Rule{Frequency: FrequencyHourly, Interval: 1},
			want: ptrTime(base.Add(time.Hour)),
		},
		{
			name: "hourly interval 3",
			from: base,
			rule: Rule{Frequency: FrequencyHourly, Interval: 3},
			want: ptrTime(base.Add(3 * time.Hour)),
		},
		{
			name: "daily interval 1",
			from: base,
			rule: Rule{Frequency: FrequencyDaily, Interval: 1},
			want: ptrTime(base.AddDate(0, 0, 1)),
		},
		{
			name: "daily interval 5",
			from: base,
			rule: Rule{Frequency: FrequencyDaily, Interval: 5},
			want: ptrTime(base.AddDate(0, 0, 5)),
		},
		{
			name: "weekly empty days interval 1",
			from: base,
			rule: Rule{Frequency: FrequencyWeekly, Interval: 1},
			want: ptrTime(base.AddDate(0, 0, 7)),
		},
		{
			name: "weekly empty days interval 2",
			from: base,
			rule: Rule{Frequency: FrequencyWeekly, Interval: 2},
			want: ptrTime(base.AddDate(0, 0, 14)),
		},
		{
			name: "weekly days picks next matching weekday",
			from: base,
			rule: Rule{
				Frequency:    FrequencyWeekly,
				Interval:     1,
				PeriodConfig: []string{"monday", "thursday"},
			},
			want: ptrTime(time.Date(2026, 3, 2, 9, 30, 0, 0, time.UTC)),
		},
		{
			name: "weekly days crosses week boundary",
			from: time.Date(2026, 3, 6, 9, 30, 0, 0, time.UTC), // Friday
			rule: Rule{
				Frequency:    FrequencyWeekly,
				Interval:     1,
				PeriodConfig: []string{"monday", "thursday"},
			},
			want: ptrTime(time.Date(2026, 3, 9, 9, 30, 0, 0, time.UTC)),
		},
		{
			name: "weekly days interval 2 skips the week between",
			from: time.Date(2026, 3, 2, 9, 30, 0, 0, time.UTC), // Monday
			rule: Rule{
				Frequency:    FrequencyWeekly,
				Interval:     2,
				PeriodConfig: []string{"monday"},
			},
			want: ptrTime(time.Date(2026, 3, 16, 9, 30, 0, 0, time.UTC)),
		},
		{
			name: "weekly days interval 2 keeps this week's later days",
			from: time.Date(2026, 3, 2, 9, 30, 0, 0, time.UTC), // Monday
			rule: Rule{
				Frequency:    FrequencyWeekly,
				Interval:     2,
				PeriodConfig: []string{"monday", "thursday"},
			},
			want: ptrTime(time.Date(2026, 3, 5, 9, 30, 0, 0, time.UTC)),
		},
		{
			name: "weekly days interval 2 after the week's last day",
			from: time.Date(2026, 3, 5, 9, 30, 0, 0, time.UTC), // Thursday
			rule: Rule{
				Frequency:    FrequencyWeekly,
				Interval:     2,
				PeriodConfig: []string{"monday", "thursday"},
			},
			want: ptrTime(time.Date(2026, 3, 16, 9, 30, 0, 0, time.UTC)),
		},
		{
			name: "monthly interval 1",
			from: base,
			rule: Rule{Frequency: FrequencyMonthly, Interval: 1},
			want: ptrTime(base.AddDate(0, 1, 0)),
		},
		{
			name: "monthly interval 2",
			from: base,
			rule: Rule{Frequency: FrequencyMonthly, Interval: 2},
			want: ptrTime(base.AddDate(0, 2, 0)),
		},
		{
			name: "yearly interval 1",
			from: base,
			rule: Rule{Frequency: FrequencyYearly, Interval: 1},
			want: ptrTime(base.AddDate(1, 0, 0)),
		},
		{
			name: "yearly interval 2",
			from: base,
			rule: Rule{Frequency: FrequencyYearly, Interval: 2},
			want: ptrTime(base.AddDate(2, 0, 0)),
		},
		{
			name: "adaptive spacing",
			from: base,
			rule: Rule{Frequency: FrequencyAdaptive, AverageSpacing: &spacing},
			want: ptrTime(base.Add(spacing)),
		},
		{
			name: "adaptive nil spacing",
			from: base,
			rule: Rule{Frequency: FrequencyAdaptive},
			want: nil,
		},
		{
			name: "adaptive zero spacing",
			from: base,
			rule: Rule{Frequency: FrequencyAdaptive, AverageSpacing: ptrDuration(0)},
			want: nil,
		},
		{
			name: "future start date clamps base",
			from: base,
			rule: Rule{Frequency: FrequencyDaily, StartDate: &futureStart},
			want: ptrTime(futureStart.AddDate(0, 0, 1)),
		},
		{
			name: "track date only truncates time",
			from: base,
			rule: Rule{Frequency: FrequencyDaily, TrackDateOnly: true},
			want: ptrTime(time.Date(2026, 3, 2, 0, 0, 0, 0, time.UTC)),
		},
		{
			name: "non-positive interval normalizes to 1",
			from: base,
			rule: Rule{Frequency: FrequencyDaily, Interval: 0},
			want: ptrTime(base.AddDate(0, 0, 1)),
		},
		{
			name: "manual has no due date",
			from: base,
			rule: Rule{Frequency: FrequencyManual},
			want: nil,
		},
		{
			name: "unknown has no due date",
			from: base,
			rule: Rule{Frequency: "sometimes"},
			want: nil,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := NextDueForRule(tt.from, tt.rule)
			if tt.want == nil {
				assert.Nil(t, got)
				return
			}
			require.NotNil(t, got)
			assert.Equal(t, *tt.want, *got)
		})
	}
}

func TestNextDueForRuleRollover(t *testing.T) {
	from := time.Now().UTC().Add(-10 * 24 * time.Hour).Truncate(time.Hour)
	got := NextDueForRule(from, Rule{
		Frequency: FrequencyDaily,
		Interval:  2,
		Rollover:  true,
	})

	require.NotNil(t, got)
	assert.False(t, got.Before(time.Now().UTC()), "rolled due date should not be in the past")
	assert.Equal(t, int64(0), got.Sub(from).Nanoseconds()%(48*time.Hour).Nanoseconds())
}

func TestNormalizeFrequency(t *testing.T) {
	assert.Equal(t, FrequencyNone, NormalizeFrequency(""))
	assert.Equal(t, FrequencyNone, NormalizeFrequency(FrequencyManual))
	assert.Equal(t, FrequencyNone, NormalizeFrequency("weekly-ish"))
	assert.Equal(t, FrequencyWeekly, NormalizeFrequency(FrequencyWeekly))
}

func TestIsScheduled(t *testing.T) {
	assert.False(t, IsScheduled(FrequencyNone))
	assert.False(t, IsScheduled(FrequencyManual))
	assert.True(t, IsScheduled(FrequencyDaily))
}

func TestNormalizeRotationType(t *testing.T) {
	assert.Equal(t, "manual", NormalizeRotationType("", FrequencyNone))
	assert.Equal(t, "schedule", NormalizeRotationType("", FrequencyWeekly))
	assert.Equal(t, "schedule", NormalizeRotationType("manual", FrequencyWeekly))
	assert.Equal(t, "round_robin", NormalizeRotationType("round_robin", FrequencyWeekly))
}

func ptrTime(t time.Time) *time.Time {
	return &t
}

func ptrDuration(d time.Duration) *time.Duration {
	return &d
}

// A monthly chore finished on the 31st is due at the end of next month, not
// in the month after (Go's AddDate turns Jan 31 + 1 month into Mar 3); a
// yearly one finished on Feb 29 is due on Feb 28.
func TestNextDueForRuleShortMonths(t *testing.T) {
	berlin, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	at := func(y int, m time.Month, d int) time.Time { return time.Date(y, m, d, 10, 0, 0, 0, berlin) }
	cases := []struct {
		name string
		from time.Time
		rule Rule
		want time.Time
	}{
		{"monthly from Jan 31", at(2027, time.January, 31), Rule{Frequency: FrequencyMonthly, Interval: 1}, at(2027, time.February, 28)},
		{"monthly from Jan 31, leap year", at(2028, time.January, 31), Rule{Frequency: FrequencyMonthly, Interval: 1}, at(2028, time.February, 29)},
		{"monthly from Mar 31", at(2027, time.March, 31), Rule{Frequency: FrequencyMonthly, Interval: 1}, at(2027, time.April, 30)},
		{"every 3 months from Nov 30", at(2026, time.November, 30), Rule{Frequency: FrequencyMonthly, Interval: 3}, at(2027, time.February, 28)},
		{"monthly from Dec 31", at(2026, time.December, 31), Rule{Frequency: FrequencyMonthly, Interval: 1}, at(2027, time.January, 31)},
		{"yearly from Feb 29", at(2028, time.February, 29), Rule{Frequency: FrequencyYearly, Interval: 1}, at(2029, time.February, 28)},
	}
	for _, tc := range cases {
		got := NextDueForRule(tc.from, tc.rule)
		if got == nil || !got.Equal(tc.want) {
			t.Errorf("%s: got %v, want %v", tc.name, got, tc.want)
		}
	}
}

// Rolling a long-missed monthly chore forward keeps its day: due on the 31st,
// it lands on each month's last day, not on the 28th from February on.
func TestNextDueForRuleRolloverKeepsMonthEnd(t *testing.T) {
	from := time.Date(2020, time.January, 31, 0, 0, 0, 0, time.UTC)
	got := NextDueForRule(from, Rule{Frequency: FrequencyMonthly, Interval: 1, TrackDateOnly: true, Rollover: true})
	if got == nil || got.Before(time.Now()) {
		t.Fatalf("got %v, want a future due date", got)
	}
	lastDay := time.Date(got.Year(), got.Month()+1, 0, 0, 0, 0, 0, time.UTC).Day()
	if got.Day() != lastDay {
		t.Errorf("got %v, want the last day of its month", got)
	}
}

// A start date is a day in the household's time zone. Stored as an instant
// (UTC), it was read as a UTC day: in Sydney a date-only chore starting on
// Mar 10 came due on Mar 10 at 11:00 instead of Mar 11 at midnight.
func TestNextDueForRuleStartDateInHouseholdZone(t *testing.T) {
	sydney, err := time.LoadLocation("Australia/Sydney")
	if err != nil {
		t.Fatal(err)
	}
	start := time.Date(2027, time.March, 10, 0, 0, 0, 0, sydney).UTC()
	from := time.Date(2027, time.March, 1, 9, 0, 0, 0, sydney)
	got := NextDueForRule(from, Rule{Frequency: FrequencyDaily, Interval: 1, StartDate: &start, TrackDateOnly: true})
	want := time.Date(2027, time.March, 11, 0, 0, 0, 0, sydney)
	if got == nil || !got.Equal(want) {
		t.Errorf("got %v, want %v", got, want)
	}

	// Weekly: the start's weekday is the household's too (Mon Mar 8 in
	// Sydney is still Sunday in UTC).
	start = time.Date(2027, time.March, 8, 0, 0, 0, 0, sydney).UTC()
	got = NextDueForRule(from, Rule{Frequency: FrequencyWeekly, Interval: 1, PeriodConfig: []string{"tuesday"}, StartDate: &start, TrackDateOnly: true})
	want = time.Date(2027, time.March, 9, 0, 0, 0, 0, sydney)
	if got == nil || !got.Equal(want) {
		t.Errorf("weekly: got %v, want %v", got, want)
	}
}

// Across the spring change a daily chore keeps its wall-clock time.
func TestNextDueForRuleAcrossDST(t *testing.T) {
	berlin, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	from := time.Date(2027, time.March, 27, 9, 0, 0, 0, berlin)
	got := NextDueForRule(from, Rule{Frequency: FrequencyDaily, Interval: 1})
	want := time.Date(2027, time.March, 28, 9, 0, 0, 0, berlin)
	if got == nil || !got.Equal(want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

// A month without the day falls on its last day (Oct 31 -> Nov 30, not
// Dec 1, which skipped November), and the next month returns to the day
// the chore started on.
func TestNextDueForRuleMonthEnd(t *testing.T) {
	oct31 := time.Date(2026, 10, 31, 9, 0, 0, 0, time.UTC)
	tests := []struct {
		name string
		from time.Time
		rule Rule
		want time.Time
	}{
		{"monthly from the 31st", oct31, Rule{Frequency: FrequencyMonthly, Interval: 1}, time.Date(2026, 11, 30, 9, 0, 0, 0, time.UTC)},
		{"into February", time.Date(2027, 1, 31, 9, 0, 0, 0, time.UTC), Rule{Frequency: FrequencyMonthly, Interval: 1}, time.Date(2027, 2, 28, 9, 0, 0, 0, time.UTC)},
		{"every two months", time.Date(2026, 12, 31, 9, 0, 0, 0, time.UTC), Rule{Frequency: FrequencyMonthly, Interval: 2}, time.Date(2027, 2, 28, 9, 0, 0, 0, time.UTC)},
		{"back to the start day", time.Date(2026, 11, 30, 9, 0, 0, 0, time.UTC), Rule{Frequency: FrequencyMonthly, Interval: 1, StartDate: &oct31}, time.Date(2026, 12, 31, 9, 0, 0, 0, time.UTC)},
		{"yearly from Feb 29", time.Date(2028, 2, 29, 9, 0, 0, 0, time.UTC), Rule{Frequency: FrequencyYearly, Interval: 1}, time.Date(2029, 2, 28, 9, 0, 0, 0, time.UTC)},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := NextDueForRule(tt.from, tt.rule)
			require.NotNil(t, got)
			assert.Equal(t, tt.want, *got)
		})
	}
}
