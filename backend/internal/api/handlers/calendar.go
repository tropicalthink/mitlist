package handlers

import (
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
	"github.com/mitlist-app/mitlist/internal/services"
)

// CalendarHandler exposes calendar aggregation endpoints.
type CalendarHandler struct {
	service *services.CalendarService
}

// NewCalendarHandler creates a new CalendarHandler.
func NewCalendarHandler(service *services.CalendarService) *CalendarHandler {
	return &CalendarHandler{service: service}
}

// RegisterRoutes mounts calendar routes.
func (h *CalendarHandler) RegisterRoutes(r chi.Router) {
	r.Get("/calendar", h.GetCalendar)
	r.Get("/calendar/ical", h.ExportICal)
}

func (h *CalendarHandler) GetCalendar(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	rng, err := h.calendarRange(r, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	// Members' synced calendars only reach clients that ask for them (old
	// builds read unknown types as meal plans) and only interactive
	// sessions: never a widget or integration credential.
	opts := services.CalendarOptions{
		IncludeExternal: wantsInclude(r, includeExternal) && !middleware.IsIntegrationCredential(r.Context()),
	}
	events, err := h.service.GetCalendarWithOptions(r.Context(), user, groupID, rng, opts)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if !wantsInclude(r, includeMealEntries) {
		events = models.WithoutMealEntries(events)
	}

	api.RespondJSON(w, http.StatusOK, map[string]any{"events": calendarFor(r, events)})
}

func (h *CalendarHandler) ExportICal(w http.ResponseWriter, r *http.Request) {
	user, ok := readerFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid UUID"})
		return
	}

	// Default to the current month if no range is given.
	if r.URL.Query().Get("from") == "" {
		now := time.Now()
		q := r.URL.Query()
		first := time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, time.UTC)
		q.Set("from", first.Format(time.DateOnly))
		if q.Get("to") == "" {
			q.Set("to", first.AddDate(0, 1, 0).Format(time.DateOnly))
		}
		r.URL.RawQuery = q.Encode()
	}
	rng, err := h.calendarRange(r, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	events, err := h.service.GetCalendar(r.Context(), user, groupID, rng)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	w.Header().Set("Content-Type", "text/calendar; charset=utf-8")
	w.Header().Set("Content-Disposition", "attachment; filename=mitlist.ics")
	w.WriteHeader(http.StatusOK)
	language := ""
	if user, ok := userFromContext(r); ok && user.Language != nil {
		language = *user.Language
	}
	w.Write([]byte(writeICal(calendarFor(r, events), language, time.Now())))
}

// writeICal writes events as an iCalendar file for a reader of language. A
// meal plan is a day (stored as that date's UTC midnight), so it is an
// all-day event: as a UTC time it showed on the day before west of UTC. Every
// event carries the DTSTAMP RFC 5545 requires. An event with no name of its
// own is named as the app names its kind, in the reader's language; no
// line carries the code's name for a kind.
func writeICal(events []models.CalendarEvent, language string, now time.Time) string {
	stamp := now.UTC().Format("20060102T150405Z")
	var b strings.Builder
	b.WriteString("BEGIN:VCALENDAR\r\n")
	b.WriteString("VERSION:2.0\r\n")
	b.WriteString("PRODID:-//mitlist//mitlist//EN\r\n")
	b.WriteString("CALSCALE:GREGORIAN\r\n")
	b.WriteString("METHOD:PUBLISH\r\n")

	for _, e := range events {
		summary := e.Title
		if summary == "" {
			summary = notifcopy.CalendarEventName(language, e.Type)
		}
		b.WriteString("BEGIN:VEVENT\r\n")
		b.WriteString(fmt.Sprintf("UID:%s@mitlist\r\n", e.ID))
		b.WriteString(fmt.Sprintf("DTSTAMP:%s\r\n", stamp))
		if e.Type == models.EventTypeMealPlan {
			b.WriteString(fmt.Sprintf("DTSTART;VALUE=DATE:%s\r\n", e.Date.UTC().Format("20060102")))
		} else {
			b.WriteString(fmt.Sprintf("DTSTART:%s\r\n", e.Date.UTC().Format("20060102T150405Z")))
		}
		b.WriteString(fmt.Sprintf("SUMMARY:%s\r\n", icalEscape(summary)))
		b.WriteString("END:VEVENT\r\n")
	}

	b.WriteString("END:VCALENDAR\r\n")
	return b.String()
}

// calendarRange reads from and to: either the reader's local midnights as
// RFC 3339 times with their offset ([from, to)), so events near midnight land
// in the week the reader sees, or bare dates (to is the last day shown), read
// as days of the household's calendar.
func (h *CalendarHandler) calendarRange(r *http.Request, groupID uuid.UUID) (services.CalendarRange, error) {
	fromStr, toStr := r.URL.Query().Get("from"), r.URL.Query().Get("to")
	if fromStr == "" || toStr == "" {
		return services.CalendarRange{}, &api.ValidationError{Field: "from,to", Message: "from and to are required"}
	}
	if from, err := time.Parse(time.RFC3339, fromStr); err == nil {
		to, err := time.Parse(time.RFC3339, toStr)
		if err != nil {
			return services.CalendarRange{}, &api.ValidationError{Field: "to", Message: "invalid time, expected RFC 3339 like from"}
		}
		return services.InstantRange(from, to), nil
	}
	from, err := time.Parse(time.DateOnly, fromStr)
	if err != nil {
		return services.CalendarRange{}, &api.ValidationError{Field: "from", Message: "invalid date, expected YYYY-MM-DD or an RFC 3339 time"}
	}
	to, err := time.Parse(time.DateOnly, toStr)
	if err != nil {
		return services.CalendarRange{}, &api.ValidationError{Field: "to", Message: "invalid date, expected YYYY-MM-DD"}
	}
	if to.Before(from) {
		return services.CalendarRange{}, &api.ValidationError{Field: "to", Message: "to must not be before from"}
	}
	if to.Sub(from) > services.MaxCalendarSpan {
		return services.CalendarRange{}, &api.ValidationError{Field: "to", Message: "the range can cover at most 366 days"}
	}
	return h.service.DayRange(r.Context(), groupID, from, to)
}

// Optional parts a client asks for with include= (several as a comma list,
// or include= repeated): an older client never asks, so it never gets them.
const (
	// includeExternal: housemates' synced calendar events.
	includeExternal = "external"
	// includeMealEntries: planned meals that are not a recipe (leftovers,
	// eating out). A client that predates them reads every meal as a recipe
	// to cook.
	includeMealEntries = "entries"
)

// wantsInclude reports whether the request asks for the optional part.
func wantsInclude(r *http.Request, part string) bool {
	for _, v := range r.URL.Query()["include"] {
		for _, p := range strings.Split(v, ",") {
			if strings.TrimSpace(p) == part {
				return true
			}
		}
	}
	return false
}

// icalEscape writes a person's words as one TEXT value: whatever they hold,
// they stay inside the line they are written on. Every kind of line end is
// written as the escaped one, and other control characters are left out.
func icalEscape(s string) string {
	s = strings.ReplaceAll(s, "\\", "\\\\")
	s = strings.ReplaceAll(s, ";", "\\;")
	s = strings.ReplaceAll(s, ",", "\\,")
	s = strings.ReplaceAll(s, "\r\n", "\n")
	var b strings.Builder
	for _, r := range s {
		switch {
		case r == '\n', r == '\r', r == 0x85, r == 0x2028, r == 0x2029:
			b.WriteString("\\n")
		case r < 0x20 && r != '\t', r == 0x7f:
		default:
			b.WriteRune(r)
		}
	}
	return b.String()
}
