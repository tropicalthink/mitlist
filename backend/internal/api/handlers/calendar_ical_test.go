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
