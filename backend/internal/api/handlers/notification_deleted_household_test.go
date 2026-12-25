package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A deleted household's notifications leave every former member's inbox and
// unread count. They stayed: the delete cleared their household, and a
// notification of no household is always shown, so the badge counted
// notifications that opened nothing. Their own (no household) stay.
func TestNotification_InboxDropsADeletedHousehold(t *testing.T) {
	clearTables(t)
	router, _ := newNotificationRouter(t)
	user := createTestUser(t, "deletedinbox@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()
	home := createNotificationTestGroup(t, user.ID, "Home")
	gone := createNotificationTestGroup(t, user.ID, "Gone")

	repo := newTestNotificationRepo()
	add := func(title string, groupID uuid.UUID, dataGroup string, at time.Time) {
		require.NoError(t, repo.CreateNotification(ctx, &models.Notification{
			ID: uuid.New(), UserID: user.ID, GroupID: groupID, Type: "test",
			Title: title, Body: title, Data: []byte(`{"group_id":"` + dataGroup + `"}`), CreatedAt: at,
		}))
	}
	now := time.Now().UTC()
	add("personal", uuid.Nil, uuid.Nil.String(), now.Add(-4*time.Minute))
	add("home", home.ID, home.ID.String(), now.Add(-3*time.Minute))
	add("gone", gone.ID, gone.ID.String(), now.Add(-2*time.Minute))
	// A household deleted before this fix left its notifications behind
	// with no household, still named in their data.
	add("orphan", uuid.Nil, uuid.NewString(), now.Add(-time.Minute))

	_, err := newTestGroupRepo().DeleteGroup(ctx, gone.ID, user.ID)
	require.NoError(t, err)

	var left int
	require.NoError(t, testDB.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE title = 'gone'`).Scan(&left))
	require.Zero(t, left, "the household's notifications go with it")

	rec := execRequest(t, router, "GET", "/notifications?limit=10", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var got []models.Notification
	parseJSONResponse(t, rec, &got)
	titles := make([]string, 0, len(got))
	for _, n := range got {
		titles = append(titles, n.Title)
	}
	require.Equal(t, []string{"home", "personal"}, titles)

	rec = execRequest(t, router, "GET", "/notifications/unread-count", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var count map[string]int
	parseJSONResponse(t, rec, &count)
	require.Equal(t, 2, count["count"])
}
