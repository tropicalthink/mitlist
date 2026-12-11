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

// A checked line was bought last time. An amount added by name (a recipe, the
// app's outbox replay) goes to the open line of that name, or to a new open
// line, never onto the ticked-off one where it stays out of sight.
func TestList_AddItemAmountSkipsBoughtLines(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addopen@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()

	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	newList := func(t *testing.T) *models.List {
		list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
		require.NoError(t, listRepo.CreateList(ctx, list))
		return list
	}
	addItem := func(t *testing.T, list *models.List, checked bool, position int) *models.ListItem {
		item := &models.ListItem{ListID: list.ID, Name: "Zwiebel", Quantity: 1, Checked: checked, Position: position}
		require.NoError(t, listRepo.CreateItem(ctx, item))
		return item
	}
	add := func(t *testing.T, list *models.List) map[string]any {
		rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", map[string]any{"name": "Zwiebel", "amount": 2}, token)
		requireStatus(t, rec, http.StatusOK)
		var resp map[string]any
		parseJSONResponse(t, rec, &resp)
		return resp
	}
	requireBought := func(t *testing.T, item *models.ListItem) {
		stored, err := listRepo.GetItemByID(ctx, item.ID)
		require.NoError(t, err)
		assert.True(t, stored.Checked, "the bought line was ticked back on")
		assert.Equal(t, 1.0, stored.Quantity, "the amount went onto the bought line")
	}

	t.Run("an open line of the same name gets the amount", func(t *testing.T) {
		list := newList(t)
		bought := addItem(t, list, true, 0)
		open := addItem(t, list, false, 1)

		resp := add(t, list)

		assert.Equal(t, open.ID.String(), resp["id"])
		assert.EqualValues(t, 3, resp["quantity"])
		requireBought(t, bought)
	})

	t.Run("with only a bought line, a new open line is made", func(t *testing.T) {
		list := newList(t)
		bought := addItem(t, list, true, 0)

		resp := add(t, list)

		assert.NotEqual(t, bought.ID.String(), resp["id"])
		assert.Equal(t, false, resp["checked"])
		assert.EqualValues(t, 2, resp["quantity"])
		requireBought(t, bought)
	})

	t.Run("removing an amount leaves the bought line alone", func(t *testing.T) {
		list := newList(t)
		bought := addItem(t, list, true, 0)
		open := addItem(t, list, false, 1)

		rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/remove", map[string]any{"name": "Zwiebel", "amount": 1}, token)
		requireStatus(t, rec, http.StatusOK)

		requireBought(t, bought)
		_, err := listRepo.GetItemByID(ctx, open.ID)
		assert.Error(t, err, "the open line should be the one removed")
	})
}
