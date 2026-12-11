package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// listFixture is a household with one shopping list, signed in as its admin.
func listFixture(t *testing.T, email string) (http.Handler, string, *models.List) {
	t.Helper()
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, email, "Password123!")
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "Groceries",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), list))
	return router, generateTestToken(user.ID), list
}

// A list reminder set offline (or a minute ahead) reaches the server after
// its time. It is kept and the reminder job sends it at once, instead of the
// queued change being refused and failing while the chip shows the reminder.
func TestList_SetListReminder_KeepsAReminderThatPassedWhileQueued(t *testing.T) {
	router, token, list := listFixture(t, "listreminderlate@example.com")
	passed := time.Now().UTC().Add(-20 * time.Minute).Truncate(time.Second)

	rec := execRequest(t, router, "PUT", "/api/v1/lists/"+list.ID.String()+"/reminder",
		map[string]any{"remind_at": passed.Format(time.RFC3339)}, token)
	requireStatus(t, rec, http.StatusOK)

	stored, err := newTestListRepo().GetListByID(context.Background(), list.ID)
	require.NoError(t, err)
	require.NotNil(t, stored.RemindAt)
	assert.True(t, stored.RemindAt.Equal(passed))
	assert.Nil(t, stored.ReminderSentAt, "still due, so the job sends it")
}
