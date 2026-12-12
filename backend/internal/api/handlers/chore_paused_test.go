package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// A chore paused through PATCH /chores/{id} (is_active false) is off the
// household's plate: its pending turn leaves the calendar and the home screen
// widget, as it already leaves the scheduler and the reminders.
func TestPausedChore_LeavesTheCalendarAndTheWidget(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "paused-chore@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{Name: "Paused", CreatedBy: user.ID}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	_, err := testDB.Exec(ctx, `UPDATE groups SET time_zone = 'UTC' WHERE id = $1`, group.ID)
	require.NoError(t, err)

	var choreID uuid.UUID
	require.NoError(t, testDB.QueryRow(ctx,
		`INSERT INTO chores (group_id, name, rotation_type, frequency) VALUES ($1, 'Bins', 'fixed', 'weekly') RETURNING id`,
		group.ID).Scan(&choreID))
	due := time.Now().UTC().Add(-time.Hour)
	_, err = testDB.Exec(ctx, `INSERT INTO chore_assignments (chore_id, user_id, status, due_date) VALUES ($1, $2, 'pending', $3)`,
		choreID, user.ID, due)
	require.NoError(t, err)

	calendar, _ := newCalendarRouter(t)
	widget := newWidgetRouter(t)
	chores, _ := newChoreRouter(t)

	onCalendar := func() bool {
		t.Helper()
		path := "/calendar?group_id=" + group.ID.String() +
			"&from=" + due.AddDate(0, 0, -1).Format("2006-01-02") + "&to=" + due.AddDate(0, 0, 1).Format("2006-01-02")
		rec := execRequest(t, calendar, http.MethodGet, path, nil, token)
		requireStatus(t, rec, http.StatusOK)
		var body struct {
			Events []models.CalendarEvent `json:"events"`
		}
		parseJSONResponse(t, rec, &body)
		for _, e := range body.Events {
			if e.Type == "chore" && e.Title == "Bins" {
				return true
			}
		}
		return false
	}
	onWidget := func() bool {
		t.Helper()
		rec := widgetRequest(t, widget, http.MethodGet, "/api/v1/widget/snapshot", "", token, nil)
		requireStatus(t, rec, http.StatusOK)
		var snapshot services.WidgetSnapshot
		parseJSONResponse(t, rec, &snapshot)
		for _, household := range snapshot.Households {
			for _, c := range household.Chores {
				if c.ID == choreID {
					return true
				}
			}
		}
		return false
	}

	require.True(t, onCalendar(), "the overdue chore is on the calendar while active")
	require.True(t, onWidget(), "the overdue chore is on the widget while active")

	rec := execRequest(t, chores, http.MethodPatch, "/api/v1/chores/"+choreID.String(), map[string]any{"is_active": false}, token)
	requireStatus(t, rec, http.StatusOK)

	require.False(t, onCalendar(), "a paused chore is still on the calendar")
	require.False(t, onWidget(), "a paused chore is still on the widget")
}
