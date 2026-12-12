package handlers

import (
	"context"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// An exported calendar is read by people in their own calendar app: no event
// may be described by its type as the code names it ("meal_plan",
// "expense"), and an event with no name of its own is named in the
// exporter's language.
func TestICal_ExportHasNoDeveloperWords(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	router, _ := newCalendarRouter(t)
	user := createTestUser(t, "icalwords@example.com", "Password123!")
	groupRepo := newTestGroupRepo()
	group := &models.Group{Name: "Words", CreatedBy: user.ID}
	require.NoError(t, groupRepo.CreateGroup(ctx, group))
	require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{GroupID: group.ID, UserID: user.ID, Role: "admin"}))

	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, q, args...)
		require.NoError(t, err)
	}
	exec(`UPDATE users SET language = 'de' WHERE id = $1`, user.ID)
	at := "2027-03-10 15:00:00+00"
	exec(`INSERT INTO expenses (group_id, payer_id, amount, description, category, date) VALUES ($1, $2, 1000, '', 'food', $3::timestamptz)`, group.ID, user.ID, at)
	exec(`INSERT INTO pinwall_posts (group_id, user_id, content, remind_at) VALUES ($1, $2, '', $3::timestamptz)`, group.ID, user.ID, at)
	var choreID string
	require.NoError(t, testDB.QueryRow(ctx, `INSERT INTO chores (group_id, name, rotation_type, frequency) VALUES ($1, 'Bins', 'fixed', 'weekly') RETURNING id`, group.ID).Scan(&choreID))
	exec(`INSERT INTO chore_assignments (chore_id, user_id, status, due_date) VALUES ($1, $2, 'pending', $3::timestamptz)`, choreID, user.ID, at)

	rec := execRequest(t, router, "GET", "/calendar/ical?group_id="+group.ID.String()+"&from=2027-03-08&to=2027-03-14", nil, generateTestToken(user.ID))
	requireStatus(t, rec, 200)
	out := rec.Body.String()
	require.Equal(t, 3, strings.Count(out, "BEGIN:VEVENT"), out)
	for _, kind := range []models.CalendarEventType{
		models.EventTypeMealPlan, models.EventTypeChore, models.EventTypeRecurringExpense, models.EventTypeExpense,
		models.EventTypePinwallReminder, models.EventTypeListReminder, models.EventTypeExternalEvent,
	} {
		require.NotContains(t, out, ":"+string(kind)+"\r\n", "no line is the bare type")
	}
	require.Contains(t, out, "SUMMARY:Ausgabe\r\n", "an expense with no description")
	require.Contains(t, out, "SUMMARY:Fotonotiz\r\n", "a reminder on a photo note")
	require.Contains(t, out, "SUMMARY:Bins\r\n")
}
