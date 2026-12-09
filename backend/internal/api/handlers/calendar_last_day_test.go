package handlers

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// The app asks for a week as from=Monday&to=Sunday, to being the last day
// shown. Everything happening on that Sunday is in the answer: an expense,
// a recurring bill, a pinwall or list reminder, a chore due that afternoon.
// Monday's (the day after) is not.
func TestCalendar_TheLastDayOfTheRangeIsIncluded(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	router, _ := newCalendarRouter(t)
	user := createTestUser(t, "calendarweek@example.com", "Password123!")
	groupRepo := newTestGroupRepo()
	group := &models.Group{Name: "Week", CreatedBy: user.ID}
	require.NoError(t, groupRepo.CreateGroup(ctx, group))
	require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{GroupID: group.ID, UserID: user.ID, Role: "admin"}))

	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, q, args...)
		require.NoError(t, err)
	}
	for _, at := range []string{"2027-03-14 15:00:00+00", "2027-03-15 15:00:00+00"} {
		exec(`INSERT INTO expenses (group_id, payer_id, amount, description, category, date) VALUES ($1, $2, 1000, 'expense '||$3, 'food', $3::timestamptz)`, group.ID, user.ID, at)
		exec(`INSERT INTO recurring_expenses (group_id, payer_id, amount, description, category, frequency, next_due) VALUES ($1, $2, 1000, 'rent '||$3, 'home', 'monthly', $3::timestamptz)`, group.ID, user.ID, at)
		exec(`INSERT INTO pinwall_posts (group_id, user_id, content, remind_at) VALUES ($1, $2, 'note '||$3, $3::timestamptz)`, group.ID, user.ID, at)
		exec(`INSERT INTO lists (group_id, name, type, remind_at) VALUES ($1, 'list '||$2::text, 'shopping', $2::timestamptz)`, group.ID, at)
		var choreID string
		require.NoError(t, testDB.QueryRow(ctx, `INSERT INTO chores (group_id, name, rotation_type, frequency) VALUES ($1, 'chore '||$2, 'fixed', 'weekly') RETURNING id`, group.ID, at).Scan(&choreID))
		exec(`INSERT INTO chore_assignments (chore_id, user_id, status, due_date) VALUES ($1, $2, 'pending', $3::timestamptz)`, choreID, user.ID, at)
	}

	rec := execRequest(t, router, "GET", "/calendar?group_id="+group.ID.String()+"&from=2027-03-08&to=2027-03-14", nil, generateTestToken(user.ID))
	requireStatus(t, rec, 200)
	var body struct {
		Events []struct {
			Type string `json:"type"`
			Date string `json:"date"`
		} `json:"events"`
	}
	parseJSONResponse(t, rec, &body)
	got := map[string][]string{}
	for _, e := range body.Events {
		got[e.Type] = append(got[e.Type], e.Date[:10])
	}
	for _, kind := range []string{"expense", "recurring_expense", "pinwall_reminder", "list_reminder", "chore"} {
		require.Equal(t, []string{"2027-03-14"}, got[kind], "%s on the last day, not the day after", kind)
	}
}
