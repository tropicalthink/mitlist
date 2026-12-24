package handlers

import (
	"net/http"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
)

// Some routes mix the household's money with other things: the calendar's
// bills, the feed's expenses, the inbox. A connection made without
// "Include financial data" (no finance scope) gets them without the money, as
// it does on the live stream. Everything such a route sends passes through
// here.

// mayReadMoney reports whether the reader may see the household's money. The
// person's own app always may.
func mayReadMoney(r *http.Request) bool {
	return middleware.HasScope(r.Context(), "finance:read")
}

// withoutMoney returns items without those isMoney picks, in a new slice.
func withoutMoney[T any](items []T, isMoney func(T) bool) []T {
	kept := make([]T, 0, len(items))
	for _, item := range items {
		if !isMoney(item) {
			kept = append(kept, item)
		}
	}
	return kept
}

func calendarFor(r *http.Request, events []models.CalendarEvent) []models.CalendarEvent {
	if mayReadMoney(r) {
		return events
	}
	return withoutMoney(events, func(e models.CalendarEvent) bool { return e.Type.IsMoney() })
}

func activityFor(r *http.Request, events []models.ActivityEvent) []models.ActivityEvent {
	if mayReadMoney(r) {
		return events
	}
	return withoutMoney(events, func(e models.ActivityEvent) bool { return e.Type.IsMoney() })
}

func notificationsFor(r *http.Request, inbox []models.Notification) []models.Notification {
	if mayReadMoney(r) {
		return inbox
	}
	return withoutMoney(inbox, func(n models.Notification) bool { return models.IsMoneyNotification(n.Type) })
}
