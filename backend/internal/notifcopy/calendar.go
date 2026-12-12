package notifcopy

import "github.com/mitlist-app/mitlist/internal/models"

// CalendarEventName is what the app calls an event of kind that has no name
// of its own (a photo-only note, an expense without a description), in
// language ("de", "de-AT"); English for a language the app does not have.
// Empty for a kind the app has no word for.
func CalendarEventName(language string, kind models.CalendarEventType) string {
	m, known := catalog[baseLanguage(language)]
	if !known {
		m = catalog["en"]
	}
	switch kind {
	case models.EventTypeMealPlan:
		return m.calendarEventMeal
	case models.EventTypeChore:
		return m.calendarEventChore
	case models.EventTypeRecurringExpense:
		return m.calendarEventRecurring
	case models.EventTypeExpense:
		return m.calendarEventExpense
	case models.EventTypePinwallReminder:
		return m.pinwallPhotoNote
	case models.EventTypeListReminder:
		return m.calendarEventListReminder
	case models.EventTypeExternalEvent:
		return m.calendarExternalBusy
	}
	return ""
}
