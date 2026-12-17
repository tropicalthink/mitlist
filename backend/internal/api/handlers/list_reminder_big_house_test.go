package handlers

import (
	"context"
	"fmt"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Past eight members a list's pushes go to the people who use it (D-59,
// D-62): its reminder too, not the forty others.
func TestListReminder_BigHouseholdRemindsOnlyTheListsFollowers(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	owner := createTestUser(t, "big-reminder-owner@example.com", "Password123!")
	group := newStreamHousehold(t, owner)
	var housemates []*models.User
	for i := range 9 {
		u := createTestUser(t, fmt.Sprintf("big-reminder-%d@example.com", i), "Password123!")
		addTestMembership(t, group.ID, u.ID, "member")
		housemates = append(housemates, u)
	}
	list := uuid.New()
	_, err := testDB.Exec(ctx, `INSERT INTO lists (id, group_id, name, type, remind_at) VALUES ($1, $2, 'Party', 'shopping', now() - interval '1 minute')`, list, group.ID)
	require.NoError(t, err)
	follower := housemates[0]
	_, err = testDB.Exec(ctx, `INSERT INTO list_notification_follows (list_id, user_id, opened_at) VALUES ($1, $2, now())`, list, follower.ID)
	require.NoError(t, err)

	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	jobs.NewListReminderWithDispatcher(testDB, notif, logger.New("test")).Run()

	rows, err := testDB.Query(ctx, `SELECT user_id FROM notifications WHERE group_id = $1 AND type = $2`, group.ID, models.NotificationTypeListReminder)
	require.NoError(t, err)
	var reminded []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		require.NoError(t, rows.Scan(&id))
		reminded = append(reminded, id)
	}
	require.NoError(t, rows.Err())
	assert.Equal(t, []uuid.UUID{follower.ID}, reminded, "a big household's list reminder went to people who do not use the list")
}
