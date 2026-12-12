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

// Adding an amount carries the item's grocery link, as a create does: a new
// line takes it, and a line without one takes it on a top-up. A line that
// has its own link keeps it.
func TestList_AddItemAmount_CarriesTheGroceryLink(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addlink@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(ctx, list))
	eggs := &models.ListItem{ListID: list.ID, Name: "Eggs", Quantity: 1, Position: 0}
	require.NoError(t, listRepo.CreateItem(ctx, eggs))

	add := func(name string, link uuid.UUID) models.ListItem {
		body := map[string]any{"name": name, "amount": 1, "canonical_item_id": link.String()}
		rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", body, token)
		requireStatus(t, rec, http.StatusOK)
		var answer models.ListItem
		parseJSONResponse(t, rec, &answer)
		stored, err := listRepo.GetItemByID(ctx, answer.ID)
		require.NoError(t, err)
		require.Equal(t, answer.CanonicalItemID, stored.CanonicalItemID, "the answer is what is stored")
		return answer
	}

	milk := uuid.New()
	added := add("Milk", milk)
	require.Equal(t, &milk, added.CanonicalItemID, "a new line takes the link")

	eggsLink := uuid.New()
	added = add("eggs", eggsLink)
	require.Equal(t, eggs.ID, added.ID)
	require.Equal(t, &eggsLink, added.CanonicalItemID, "a line without a link takes it")

	added = add("Milk", uuid.New())
	require.EqualValues(t, 2, added.Quantity)
	require.Equal(t, &milk, added.CanonicalItemID, "a line keeps its own link")
}
