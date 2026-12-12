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

// After leaving a household its notifications leave the inbox and the unread
// count: tapping one switched the app into the household the person had left.
// Their own notifications (no household) and those of households they still
// live in stay.
func TestNotification_InboxDropsHouseholdsYouLeft(t *testing.T) {
	clearTables(t)
	router, _ := newNotificationRouter(t)
	user := createTestUser(t, "leftinbox@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()
	home := createNotificationTestGroup(t, user.ID, "Home")
	old := createNotificationTestGroup(t, user.ID, "Old flat")

	repo := newTestNotificationRepo()
	add := func(title string, groupID uuid.UUID, at time.Time) {
		require.NoError(t, repo.CreateNotification(ctx, &models.Notification{
			ID: uuid.New(), UserID: user.ID, GroupID: groupID, Type: "test",
			Title: title, Body: title, CreatedAt: at,
		}))
	}
	now := time.Now().UTC()
	add("personal", uuid.Nil, now.Add(-3*time.Minute))
	add("home", home.ID, now.Add(-2*time.Minute))
	add("old flat", old.ID, now.Add(-time.Minute))
	_, err := testDB.Exec(ctx, `UPDATE group_memberships SET left_at = NOW() WHERE group_id = $1 AND user_id = $2`, old.ID, user.ID)
	require.NoError(t, err)

	titles := func(path string) []string {
		rec := execRequest(t, router, "GET", path, nil, token)
		requireStatus(t, rec, http.StatusOK)
		var got []models.Notification
		parseJSONResponse(t, rec, &got)
		out := make([]string, 0, len(got))
		for _, n := range got {
			out = append(out, n.Title)
		}
		return out
	}
	require.Equal(t, []string{"home", "personal"}, titles("/notifications?limit=10"))
	cursor := now.Format(time.RFC3339Nano)
	require.Equal(t, []string{"home", "personal"}, titles("/notifications?limit=10&before_created_at="+cursor+"&before_id="+uuid.Nil.String()),
		"the next page too")

	rec := execRequest(t, router, "GET", "/notifications/unread-count", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var count map[string]int
	parseJSONResponse(t, rec, &count)
	require.Equal(t, 2, count["count"])
}
