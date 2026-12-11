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

// An item added with its grocery link (a meal plan's ingredients, a
// housemate's phone, a home screen widget) comes back with it: the server's
// meal plan dedupe and every other phone match items by it.
func TestListItems_ComeBackWithTheirCanonicalID(t *testing.T) {
	router, token, list := listFixture(t, "listcanonical@example.com")
	canonical := uuid.New()
	items := "/api/v1/lists/" + list.ID.String() + "/items"

	rec := execRequest(t, router, "POST", items,
		map[string]any{"name": "oat milk", "quantity": 1, "canonical_item_id": canonical.String()}, token)
	requireStatus(t, rec, http.StatusCreated)
	var created map[string]any
	parseJSONResponse(t, rec, &created)

	rec = execRequest(t, router, "GET", items, nil, token)
	requireStatus(t, rec, http.StatusOK)
	var listed []map[string]any
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 1)
	assert.Equal(t, canonical.String(), listed[0]["canonical_item_id"])

	// The answer to an edit, which the phone stores as the item, keeps it.
	rec = execRequest(t, router, "PATCH", items+"/"+created["id"].(string),
		map[string]any{"checked": true}, token)
	requireStatus(t, rec, http.StatusOK)
	var edited map[string]any
	parseJSONResponse(t, rec, &edited)
	assert.Equal(t, canonical.String(), edited["canonical_item_id"])
}
