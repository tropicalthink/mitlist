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

// Clearing checked items answers with the ids it removed. The device that
// cleared skips the event its own write publishes, so without them it would
// keep showing items a housemate checked that it never heard were checked.
func TestList_ClearCheckedAnswersWithTheItemsItRemoved(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "clear-ids@example.com", "Password123!")
	token := generateTestToken(user.ID)
	house := createGroceryTestGroup(t, user.ID, "Clear ids")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: house.ID, Name: "Shop", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	checked := map[string]bool{}
	for i, name := range []string{"milk", "eggs", "bread"} {
		item := &models.ListItem{ID: uuid.New(), ListID: list.ID, Name: name, Quantity: 1, Checked: i < 2, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
		require.NoError(t, listRepo.CreateItem(context.Background(), item))
		if item.Checked {
			checked[item.ID.String()] = true
		}
	}

	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/clear", map[string]any{"only_checked": true}, token)
	requireStatus(t, rec, http.StatusOK)
	var body struct {
		Deleted    int      `json:"deleted"`
		DeletedIDs []string `json:"deleted_ids"`
	}
	parseJSONResponse(t, rec, &body)
	require.Equal(t, 2, body.Deleted)
	require.Len(t, body.DeletedIDs, 2)
	for _, id := range body.DeletedIDs {
		require.True(t, checked[id], "cleared %s, which was not checked", id)
	}
}
