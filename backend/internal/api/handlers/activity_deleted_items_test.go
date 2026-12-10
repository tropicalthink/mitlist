package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// The household feed does not list an item that was deleted from its list.
func TestActivityFeed_SkipsDeletedListItems(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newRecipeVisWorld(t)
	ctx := context.Background()
	now := time.Now().UTC()
	lists := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: w.flat1.ID, Name: "Groceries", Type: "shopping", CreatedAt: now, UpdatedAt: now}
	require.NoError(t, lists.CreateList(ctx, list))
	kept := &models.ListItem{ID: uuid.New(), ListID: list.ID, Name: "Oat milk", Quantity: 1, AddedBy: &w.alice.ID, CreatedAt: now, UpdatedAt: now}
	gone := &models.ListItem{ID: uuid.New(), ListID: list.ID, Name: "Typo item", Quantity: 1, AddedBy: &w.alice.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, lists.CreateItem(ctx, kept))
	require.NoError(t, lists.CreateItem(ctx, gone))
	require.NoError(t, lists.SoftDeleteItem(ctx, gone.ID))

	rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, "/api/v1/activity?group_id="+w.flat1.ID.String()+"&limit=50", nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var feed struct {
		Events []models.ActivityEvent `json:"events"`
	}
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &feed))
	var items []string
	for _, e := range feed.Events {
		if e.Type == "list_item_added" {
			items = append(items, e.Title)
		}
	}
	require.Equal(t, []string{"Oat milk"}, items)
}
