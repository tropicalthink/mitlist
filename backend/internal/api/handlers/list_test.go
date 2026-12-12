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

func TestList_CreateList(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "list@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "List Group",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")

	body := map[string]any{"group_id": group.ID.String(), "name": "Shopping", "type": "shopping"}
	rec := execRequest(t, router, "POST", "/api/v1/lists", body, token)
	requireStatus(t, rec, http.StatusCreated)

	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, "Shopping", resp["name"])
}

func TestList_CreateList_Unauthorized(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)

	body := map[string]any{"name": "Shopping", "type": "shopping"}
	rec := execRequest(t, router, "POST", "/api/v1/lists", body, "")
	requireStatus(t, rec, http.StatusUnauthorized)
}

func TestList_GetList(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "getlist@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))

	rec := execRequest(t, router, "GET", "/api/v1/lists/"+list.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)

	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, "My List", resp["name"])
}

func TestList_GetList_NotFound(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "nflist@example.com", "Password123!")
	token := generateTestToken(user.ID)

	rec := execRequest(t, router, "GET", "/api/v1/lists/"+uuid.New().String(), nil, token)
	requireStatus(t, rec, http.StatusNotFound)
}

func TestList_UpdateList(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "updatelist@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "Old",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))

	body := map[string]any{"name": "New Name", "type": "todo"}
	rec := execRequest(t, router, "PATCH", "/api/v1/lists/"+list.ID.String(), body, token)
	requireStatus(t, rec, http.StatusOK)

	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, "New Name", resp["name"])
}

func TestList_SetListReminder(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "listreminder@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "Groceries",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	url := "/api/v1/lists/" + list.ID.String() + "/reminder"

	remindAt := time.Now().UTC().Add(3 * time.Hour).Truncate(time.Second)
	rec := execRequest(t, router, "PUT", url, map[string]any{"remind_at": remindAt.Format(time.RFC3339)}, token)
	requireStatus(t, rec, http.StatusOK)
	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	gotRemindAt, err := time.Parse(time.RFC3339, resp["remind_at"].(string))
	require.NoError(t, err)
	assert.True(t, gotRemindAt.Equal(remindAt))

	stored, err := listRepo.GetListByID(context.Background(), list.ID)
	require.NoError(t, err)
	require.NotNil(t, stored.RemindAt)
	assert.True(t, stored.RemindAt.Equal(remindAt))

	// Garbage timestamp is rejected.
	rec = execRequest(t, router, "PUT", url, map[string]any{"remind_at": "tomorrow-ish"}, token)
	requireStatus(t, rec, http.StatusBadRequest)

	// null clears the reminder.
	rec = execRequest(t, router, "PUT", url, map[string]any{"remind_at": nil}, token)
	requireStatus(t, rec, http.StatusOK)
	stored, err = listRepo.GetListByID(context.Background(), list.ID)
	require.NoError(t, err)
	assert.Nil(t, stored.RemindAt)
}

func TestList_DeleteList(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "dellist@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "ToDelete",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))

	rec := execRequest(t, router, "DELETE", "/api/v1/lists/"+list.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusNoContent)

	rec = execRequest(t, router, "GET", "/api/v1/lists/"+list.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusNotFound)
}

func TestList_CreateItem(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "item@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))

	body := map[string]any{"name": "Milk", "quantity": 2, "unit": "L"}
	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items", body, token)
	requireStatus(t, rec, http.StatusCreated)

	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, "Milk", resp["name"])
}

func TestList_ListItems(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "listitems@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	item := &models.ListItem{
		ID:        uuid.New(),
		ListID:    list.ID,
		Name:      "Eggs",
		Quantity:  12,
		Unit:      "pcs",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item))

	rec := execRequest(t, router, "GET", "/api/v1/lists/"+list.ID.String()+"/items", nil, token)
	requireStatus(t, rec, http.StatusOK)

	var resp []map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Len(t, resp, 1)
}

func TestList_UpdateItem(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "upditem@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	item := &models.ListItem{
		ID:        uuid.New(),
		ListID:    list.ID,
		Name:      "Bread",
		Quantity:  1,
		Unit:      "loaf",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item))

	body := map[string]any{"name": "Sourdough", "quantity": 2, "unit": "loaf", "checked": true, "position": 1}
	rec := execRequest(t, router, "PATCH", "/api/v1/lists/"+list.ID.String()+"/items/"+item.ID.String(), body, token)
	requireStatus(t, rec, http.StatusOK)

	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, "Sourdough", resp["name"])
}

func TestList_UpdateItem_OptimisticConcurrency(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "concitem@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID: uuid.New(), Name: "G", CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID: uuid.New(), GroupID: group.ID, Name: "My List", Type: "shopping",
		CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	itemUpdatedAt := time.Now().UTC()
	item := &models.ListItem{
		ID: uuid.New(), ListID: list.ID, Name: "Bread", Quantity: 1, Unit: "loaf",
		CreatedAt: itemUpdatedAt, UpdatedAt: itemUpdatedAt,
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item))

	url := "/api/v1/lists/" + list.ID.String() + "/items/" + item.ID.String()

	// Stale base (the row has moved on since) -> 409 with the current item.
	staleBody := map[string]any{
		"name":                "Sourdough",
		"quantity":            2,
		"expected_updated_at": itemUpdatedAt.Add(-time.Hour),
	}
	rec := execRequest(t, router, "PATCH", url, staleBody, token)
	requireStatus(t, rec, http.StatusConflict)
	var conflict map[string]any
	parseJSONResponse(t, rec, &conflict)
	assert.Equal(t, "conflict", conflict["error"])
	assert.NotNil(t, conflict["current"], "409 must carry the current server item")

	// Correct base, truncated to the second -> succeeds. This is the key
	// regression: the Flutter client stores updated_at in Drift, whose default
	// DateTime storage is unix SECONDS, so the base it sends back has its
	// sub-second component dropped. That must NOT read as a conflict against the
	// sub-second DB value — otherwise every edit 409s.
	secondBase := itemUpdatedAt.Truncate(time.Second)
	freshBody := map[string]any{
		"name":                "Sourdough",
		"quantity":            2,
		"expected_updated_at": secondBase,
	}
	rec = execRequest(t, router, "PATCH", url, freshBody, token)
	requireStatus(t, rec, http.StatusOK)
}

func TestList_DeleteItem(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "delitem@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	item := &models.ListItem{
		ID:        uuid.New(),
		ListID:    list.ID,
		Name:      "Butter",
		Quantity:  1,
		Unit:      "pack",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item))

	rec := execRequest(t, router, "DELETE", "/api/v1/lists/"+list.ID.String()+"/items/"+item.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusNoContent)
}

func TestList_RestoreItem(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "restoreitem@example.com", "Password123!")
	token := generateTestToken(user.ID)
	outsider := createTestUser(t, "restoreoutsider@example.com", "Password123!")
	outsiderToken := generateTestToken(outsider.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	item := &models.ListItem{
		ID:        uuid.New(),
		ListID:    list.ID,
		Name:      "Butter",
		Quantity:  2,
		Unit:      "pack",
		Checked:   true,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item))
	stored, err := listRepo.GetItemByID(context.Background(), item.ID)
	require.NoError(t, err)

	itemURL := "/api/v1/lists/" + list.ID.String() + "/items/" + item.ID.String()
	rec := execRequest(t, router, "DELETE", itemURL, nil, token)
	requireStatus(t, rec, http.StatusNoContent)

	// A non-member cannot bring it back.
	rec = execRequest(t, router, "POST", itemURL+"/restore", nil, outsiderToken)
	assert.NotEqual(t, http.StatusOK, rec.Code)

	rec = execRequest(t, router, "POST", itemURL+"/restore", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, item.ID.String(), resp["id"])

	restored, err := listRepo.GetItemByID(context.Background(), item.ID)
	require.NoError(t, err, "the same row is back, under the same id")
	assert.Equal(t, stored.Position, restored.Position)
	assert.True(t, restored.Checked)
	assert.Equal(t, 2.0, restored.Quantity)

	// Idempotent: a repeat (a retried outbox op) succeeds too.
	rec = execRequest(t, router, "POST", itemURL+"/restore", nil, token)
	requireStatus(t, rec, http.StatusOK)

	// An item the list never had is a 404, which the app reads as "re-create".
	rec = execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/"+uuid.New().String()+"/restore", nil, token)
	requireStatus(t, rec, http.StatusNotFound)
}

func TestList_AddRemoveAndClearItems(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "listops@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "Shopping",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))

	addBody := map[string]any{"name": "Milk", "amount": 2, "unit": "L", "note": "whole"}
	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", addBody, token)
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", addBody, token)
	requireStatus(t, rec, http.StatusOK)
	var added map[string]any
	parseJSONResponse(t, rec, &added)
	assert.EqualValues(t, 4, added["quantity"])
	assert.Equal(t, "whole", added["note"])

	removeBody := map[string]any{"name": "Milk", "amount": 1, "unit": "L"}
	rec = execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/remove", removeBody, token)
	requireStatus(t, rec, http.StatusOK)
	var removed map[string]any
	parseJSONResponse(t, rec, &removed)
	assert.Equal(t, false, removed["removed"])

	rec = execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/clear", map[string]any{"only_checked": false}, token)
	requireStatus(t, rec, http.StatusOK)
	var cleared map[string]any
	parseJSONResponse(t, rec, &cleared)
	assert.EqualValues(t, 1, cleared["deleted"])
}

// Bought last time (ticked off), an item added again is a fresh need: "2
// milk" makes the open line 2, not 2 more on top of what was bought.
func TestList_AddingATickedItemStartsAFreshAmount(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addticked@example.com", "Password123!")
	token := generateTestToken(user.ID)
	groupRepo := newTestGroupRepo()
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), list))
	base := "/api/v1/lists/" + list.ID.String()

	addBody := map[string]any{"name": "Milk", "amount": 2, "unit": "L"}
	rec := execRequest(t, router, "POST", base+"/items/add", addBody, token)
	requireStatus(t, rec, http.StatusOK)
	var milk map[string]any
	parseJSONResponse(t, rec, &milk)
	requireStatus(t, execRequest(t, router, "PATCH", base+"/items/"+milk["id"].(string), map[string]any{"checked": true}, token), http.StatusOK)

	rec = execRequest(t, router, "POST", base+"/items/add", addBody, token)
	requireStatus(t, rec, http.StatusOK)
	var again map[string]any
	parseJSONResponse(t, rec, &again)
	assert.EqualValues(t, 2, again["quantity"])
	assert.Equal(t, false, again["checked"])
}

// With an open Milk and a ticked Milk above it (two housemates added it
// offline), "2 milk" tops up the open line rather than reopening the
// bought one next to it.
func TestList_AddingTopsUpTheOpenLine(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addopen@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	ticked := &models.ListItem{ListID: list.ID, Name: "Milk", Quantity: 2, Unit: "L", Checked: true, Position: 0}
	open := &models.ListItem{ListID: list.ID, Name: "Milk", Quantity: 1, Unit: "L", Position: 1}
	require.NoError(t, listRepo.CreateItem(context.Background(), ticked))
	require.NoError(t, listRepo.CreateItem(context.Background(), open))

	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", map[string]any{"name": "Milk", "amount": 2, "unit": "L"}, token)
	requireStatus(t, rec, http.StatusOK)
	var added map[string]any
	parseJSONResponse(t, rec, &added)
	assert.Equal(t, open.ID.String(), added["id"])
	assert.EqualValues(t, 3, added["quantity"])
}

// A recipe's "eggs" tops up the "Eggs" already on the list, as the batch add
// does, rather than opening a second line beside it.
func TestList_AddingTopsUpALineWrittenAnotherWay(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addspelling@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	eggs := &models.ListItem{ListID: list.ID, Name: "Eggs", Quantity: 1, Unit: "Pack", Position: 0}
	require.NoError(t, listRepo.CreateItem(context.Background(), eggs))

	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", map[string]any{"name": "eggs", "amount": 2, "unit": "pack"}, token)
	requireStatus(t, rec, http.StatusOK)
	var added map[string]any
	parseJSONResponse(t, rec, &added)
	assert.Equal(t, eggs.ID.String(), added["id"])
	assert.Equal(t, "Eggs", added["name"])
	assert.EqualValues(t, 3, added["quantity"])
	items, err := listRepo.ListItemsByList(context.Background(), list.ID, 0, 0)
	require.NoError(t, err)
	assert.Len(t, items, 1)
}

// Adding a recipe tops up an item someone wrote a note on: the note stays.
func TestList_AddingKeepsANoteSomeoneWrote(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addnote@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	milk := &models.ListItem{ListID: list.ID, Name: "Milk", Quantity: 1, Note: "the oat one", Position: 0}
	require.NoError(t, listRepo.CreateItem(context.Background(), milk))

	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", map[string]any{"name": "Milk", "amount": 1, "note": "From the recipe: Pancakes"}, token)
	requireStatus(t, rec, http.StatusOK)
	var added map[string]any
	parseJSONResponse(t, rec, &added)
	assert.Equal(t, milk.ID.String(), added["id"])
	assert.Equal(t, "the oat one", added["note"])
}

func TestList_ReorderItems(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "reorder@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "My List",
		Type:      "shopping",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateList(context.Background(), list))
	item1 := &models.ListItem{
		ID:        uuid.New(),
		ListID:    list.ID,
		Name:      "A",
		Quantity:  1,
		Unit:      "u",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item1))
	item2 := &models.ListItem{
		ID:        uuid.New(),
		ListID:    list.ID,
		Name:      "B",
		Quantity:  1,
		Unit:      "u",
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, listRepo.CreateItem(context.Background(), item2))

	body := map[string]any{"item_ids": []string{item2.ID.String(), item1.ID.String()}}
	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/reorder", body, token)
	requireStatus(t, rec, http.StatusNoContent)
}

// A list item the app edits twice must not conflict with itself: the app keeps
// the item from the first edit's answer and sends its updated_at as the base
// of the next one, so that answer has to carry the row's new updated_at.
func TestList_UpdateItem_AnswerCarriesTheNewBaseForTheNextEdit(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "rebase@example.com", "Password123!")
	token := generateTestToken(user.ID)
	list, item := seedListItemEditedAnHourAgo(t, user.ID)
	url := "/api/v1/lists/" + list.ID.String() + "/items/" + item.ID.String()

	first := execRequest(t, router, "PATCH", url, map[string]any{
		"name": "Sourdough", "expected_updated_at": item.UpdatedAt,
	}, token)
	requireStatus(t, first, http.StatusOK)
	var edited models.ListItem
	parseJSONResponse(t, first, &edited)

	second := execRequest(t, router, "PATCH", url, map[string]any{
		"quantity": 2, "expected_updated_at": edited.UpdatedAt,
	}, token)
	requireStatus(t, second, http.StatusOK)
}

// Reordering is not an edit of an item: an edit queued behind a reorder (the
// app sends a visit's reorder and edits together when the person leaves the
// list) must not be refused as "changed by someone else".
func TestList_ReorderItems_DoesNotConflictWithAnEditBasedBeforeIt(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "reorderbase@example.com", "Password123!")
	token := generateTestToken(user.ID)
	list, item := seedListItemEditedAnHourAgo(t, user.ID)
	other := &models.ListItem{ID: uuid.New(), ListID: list.ID, Name: "Milk", Quantity: 1}
	require.NoError(t, newTestListRepo().CreateItem(context.Background(), other))

	rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/reorder", map[string]any{
		"item_ids": []string{other.ID.String(), item.ID.String()},
	}, token)
	requireStatus(t, rec, http.StatusNoContent)

	rec = execRequest(t, router, "PATCH", "/api/v1/lists/"+list.ID.String()+"/items/"+item.ID.String(), map[string]any{
		"quantity": 3, "expected_updated_at": item.UpdatedAt,
	}, token)
	requireStatus(t, rec, http.StatusOK)

	items, err := newTestListRepo().ListItemsByList(context.Background(), list.ID, 10, 0)
	require.NoError(t, err)
	positions := map[uuid.UUID]int{}
	for _, it := range items {
		positions[it.ID] = it.Position
	}
	assert.Equal(t, 0, positions[other.ID])
	assert.Equal(t, 1, positions[item.ID])
}

// seedListItemEditedAnHourAgo makes a household of one, a list and an item
// whose last change was an hour ago, and returns the list and the item as
// the app holds it.
func seedListItemEditedAnHourAgo(t *testing.T, userID uuid.UUID) (*models.List, *models.ListItem) {
	t.Helper()
	ctx := context.Background()
	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: userID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, userID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "L", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(ctx, list))
	item := &models.ListItem{ID: uuid.New(), ListID: list.ID, Name: "Bread", Quantity: 1}
	require.NoError(t, listRepo.CreateItem(ctx, item))
	_, err := testDB.Exec(ctx, `UPDATE list_items SET updated_at = NOW() - INTERVAL '1 hour' WHERE id = $1`, item.ID)
	require.NoError(t, err)
	item, err = listRepo.GetItemByID(ctx, item.ID)
	require.NoError(t, err)
	return list, item
}
