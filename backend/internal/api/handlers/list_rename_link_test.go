package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A renamed item names another thing: the grocery link of its old words must
// not stay on it, or receipts tick the renamed row, purchases count as the old
// item and the aisle is wrong. A change of case or spacing is the same words
// and keeps the link; an edit that names a link sets that one.
func TestList_UpdateItem_RenameDropsTheOldGroceryLink(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "relink@example.com", "Password123!")
	token := generateTestToken(user.ID)
	list, item := seedListItemEditedAnHourAgo(t, user.ID)
	ctx := context.Background()
	url := "/api/v1/lists/" + list.ID.String() + "/items/" + item.ID.String()

	link := func(id uuid.UUID) {
		_, err := testDB.Exec(ctx, `UPDATE list_items SET canonical_item_id = $1 WHERE id = $2`, id, item.ID)
		require.NoError(t, err)
	}
	stored := func() *uuid.UUID {
		got, err := newTestListRepo().GetItemByID(ctx, item.ID)
		require.NoError(t, err)
		return got.CanonicalItemID
	}
	patch := func(body map[string]any) models.ListItem {
		rec := execRequest(t, router, "PATCH", url, body, token)
		requireStatus(t, rec, http.StatusOK)
		var answer models.ListItem
		parseJSONResponse(t, rec, &answer)
		return answer
	}

	bread := uuid.New()
	link(bread)
	answer := patch(map[string]any{"name": " bread "})
	require.Equal(t, &bread, answer.CanonicalItemID, "same words, other case and spacing")
	require.Equal(t, &bread, stored())

	answer = patch(map[string]any{"name": "Oat milk"})
	require.Nil(t, answer.CanonicalItemID, "the answer must not carry the old link")
	require.Nil(t, stored(), "the row must not keep the old link")

	oatMilk := uuid.New()
	answer = patch(map[string]any{"name": "Oat drink", "canonical_item_id": oatMilk.String()})
	require.Equal(t, &oatMilk, answer.CanonicalItemID)
	require.Equal(t, &oatMilk, stored())

	answer = patch(map[string]any{"quantity": 2})
	require.Equal(t, &oatMilk, answer.CanonicalItemID, "an edit that keeps the name keeps the link")
}
