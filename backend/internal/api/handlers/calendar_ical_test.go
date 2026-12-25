package handlers

import (
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A meal plan is a day, not an instant: exported as a UTC time, a dinner
// showed on the day before in the Americas. Every event carries the DTSTAMP
// RFC 5545 requires.
func TestICal_MealPlansAreAllDayAndEveryEventIsStamped(t *testing.T) {
	now := time.Date(2026, 12, 11, 8, 0, 0, 0, time.UTC)
	out := writeICal([]models.CalendarEvent{
		{ID: "m1", Type: models.EventTypeMealPlan, Title: "Lasagne", Date: time.Date(2026, 12, 11, 0, 0, 0, 0, time.UTC)},
		{ID: "c1", Type: models.EventTypeChore, Title: "Bins", Date: time.Date(2026, 12, 12, 9, 30, 0, 0, time.UTC)},
	}, "en", now)

	assert.Contains(t, out, "DTSTART;VALUE=DATE:20261211\r\n")
	assert.Contains(t, out, "DTSTART:20261212T093000Z\r\n")
	assert.Equal(t, 2, strings.Count(out, "DTSTAMP:20261211T080000Z\r\n"))
}

// A reminder on a photo-only note has a name in the file, not its type.
func TestICal_APhotoNoteReminderHasAName(t *testing.T) {
	out := writeICal([]models.CalendarEvent{
		{ID: "p1", Type: models.EventTypePinwallReminder, Title: "", Date: time.Date(2026, 12, 12, 9, 0, 0, 0, time.UTC)},
	}, "en", time.Date(2026, 12, 11, 8, 0, 0, 0, time.UTC))
	assert.Contains(t, out, "SUMMARY:Photo note\r\n")
}

// Whatever a name holds, it stays the one line it is written on: a file's
// lines are only the ones the server wrote.
func TestICal_ANameIsOneLineWhateverItHolds(t *testing.T) {
	for _, name := range []string{
		"Bins\rEND:VEVENT\rBEGIN:VEVENT\rSUMMARY:other",
		"Bins\r\nEND:VEVENT",
		"Bins\nEND:VEVENT",
		"Bins" + string(rune(0x2028)) + "END:VEVENT",
		"Bins" + string(rune(0x85)) + "END:VEVENT",
		"Bins\x00\x0b\x0c END:VEVENT",
	} {
		out := writeICal([]models.CalendarEvent{
			{ID: "c1", Type: models.EventTypeChore, Title: name, Date: time.Date(2026, 12, 12, 9, 30, 0, 0, time.UTC)},
		}, "en", time.Date(2026, 12, 11, 8, 0, 0, 0, time.UTC))
		lines := strings.Split(strings.TrimSuffix(out, "\r\n"), "\r\n")
		assert.Len(t, lines, 12, "%q", name)
		for _, line := range lines {
			assert.False(t, strings.ContainsAny(line, "\r\n\x00\x0b\x0c"+string(rune(0x2028))+string(rune(0x85))), "%q in %q", name, line)
		}
	}
	assert.Equal(t, "Milk\\, eggs\\; bread\\nand more", icalEscape("Milk, eggs; bread\nand more"))
}
