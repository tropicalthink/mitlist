package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// A list's reminder moved to a new time while the old one is going out
// still comes at the new time: the job marks only the time it sent.
func TestListReminder_MovedWhileTheOldOneGoesOutStillComes(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "listremindermoved@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()

	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(ctx, list))
	// Due now (the API takes only future times, so the clock has passed it).
	_, err := testDB.Exec(ctx, `UPDATE lists SET remind_at = $2 WHERE id = $1`, list.ID, time.Now().UTC().Add(-10*time.Minute))
	require.NoError(t, err)

	later := time.Now().UTC().Add(3 * time.Hour).Truncate(time.Second)
	notif := services.NewNotificationService(newTestNotificationRepo(), newTestActivityRepo(), newTestGroupRepo(), newTestPushService())
	job := jobs.NewListReminderWithDispatcher(testDB, rescheduleWhileSending{
		ReliableNotificationDispatcher: notif,
		during: func() {
			rec := execRequest(t, router, "PUT", "/api/v1/lists/"+list.ID.String()+"/reminder",
				map[string]any{"remind_at": later.Format(time.RFC3339)}, token)
			requireStatus(t, rec, http.StatusOK)
		},
	}, logger.New("test"))
	job.Run()

	stored, err := listRepo.GetListByID(ctx, list.ID)
	require.NoError(t, err)
	require.NotNil(t, stored.RemindAt)
	require.True(t, stored.RemindAt.Equal(later))
	require.Nil(t, stored.ReminderSentAt, "the new time has not been sent yet")
}
