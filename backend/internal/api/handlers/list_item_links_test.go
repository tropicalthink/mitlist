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

// linksWorld is a household with a list, a planned meal and a chore, and a
// second household with its own meal and chore.
type linksWorld struct {
	listOpsFixture
	meal, chore           uuid.UUID
	otherMeal, otherChore uuid.UUID
}

func newLinksWorld(t *testing.T) linksWorld {
	t.Helper()
	w := linksWorld{listOpsFixture: newListOpsFixture(t, "links@example.com")}
	ctx := context.Background()
	other := &models.Group{ID: uuid.New(), Name: "Elsewhere", CreatedBy: w.user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, other))
	meal := func(group uuid.UUID) (id uuid.UUID) {
		require.NoError(t, testDB.QueryRow(ctx, `INSERT INTO meal_plans (group_id, date, kind) VALUES ($1, CURRENT_DATE, 'out') RETURNING id`, group).Scan(&id))
		return id
	}
	chore := func(group uuid.UUID) (id uuid.UUID) {
		require.NoError(t, testDB.QueryRow(ctx, `INSERT INTO chores (group_id, name, rotation_type, frequency) VALUES ($1, 'Bathroom', 'fixed', 'weekly') RETURNING id`, group).Scan(&id))
		return id
	}
	w.meal, w.chore = meal(w.group.ID), chore(w.group.ID)
	w.otherMeal, w.otherChore = meal(other.ID), chore(other.ID)
	return w
}

func (w linksWorld) item(t *testing.T, id uuid.UUID) *models.ListItem {
	t.Helper()
	item, err := newTestListRepo().GetItemByID(context.Background(), id)
	require.NoError(t, err)
	return item
}

// A line says what it is for (plans/072 threads): the create, the answer,
// the list read and an edit carry the links, and a link to another
// household's meal or chore is dropped while the line is saved.
func TestListItemLinks_CreateReadAndEdit(t *testing.T) {
	w := newLinksWorld(t)
	router, _ := newListRouter(t)
	items := "/api/v1/lists/" + w.listID.String() + "/items"

	rec := execRequest(t, router, http.MethodPost, items, map[string]any{
		"name": "Rice", "for_meal_plan_id": w.meal, "for_chore_id": w.chore,
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var rice models.ListItem
	parseJSONResponse(t, rec, &rice)
	require.Equal(t, &w.meal, rice.ForMealPlanID)
	require.Equal(t, &w.chore, rice.ForChoreID)
	require.Equal(t, &w.meal, w.item(t, rice.ID).ForMealPlanID, "the answer is what is stored")

	rec = execRequest(t, router, http.MethodPost, items, map[string]any{
		"name": "Bleach", "for_meal_plan_id": w.otherMeal, "for_chore_id": w.otherChore,
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var bleach models.ListItem
	parseJSONResponse(t, rec, &bleach)
	require.Nil(t, bleach.ForMealPlanID, "another household's meal is no link")
	require.Nil(t, bleach.ForChoreID, "another household's chore is no link")

	rec = execRequest(t, router, http.MethodPost, items, map[string]any{
		"name": "Ghost", "for_meal_plan_id": uuid.New(),
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)

	rec = execRequest(t, router, http.MethodGet, items, nil, w.token)
	requireStatus(t, rec, http.StatusOK)
	var listed []models.ListItem
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 3)
	require.Equal(t, &w.meal, listed[0].ForMealPlanID)
	require.Equal(t, &w.chore, listed[0].ForChoreID)

	rec = execRequest(t, router, http.MethodPatch, items+"/"+bleach.ID.String(), map[string]any{"for_chore_id": w.chore}, w.token)
	requireStatus(t, rec, http.StatusOK)
	var edited models.ListItem
	parseJSONResponse(t, rec, &edited)
	require.Equal(t, &w.chore, edited.ForChoreID)
	require.Nil(t, edited.ForMealPlanID)

	rec = execRequest(t, router, http.MethodPatch, items+"/"+bleach.ID.String(), map[string]any{"for_meal_plan_id": w.otherMeal, "checked": true}, w.token)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &edited)
	require.True(t, edited.Checked, "the rest of the edit is saved")
	require.Nil(t, edited.ForMealPlanID, "another household's meal is no link")
	require.Equal(t, &w.chore, edited.ForChoreID, "a link left out stays")
}

// An added amount makes a line with the links, and tops up a line for
// nothing with them; a line already for a meal stays for it.
func TestListItemLinks_AddAmount(t *testing.T) {
	w := newLinksWorld(t)
	router, _ := newListRouter(t)
	add := func(name string, body map[string]any) models.ListItem {
		t.Helper()
		body["name"], body["amount"] = name, 1
		rec := execRequest(t, router, http.MethodPost, "/api/v1/lists/"+w.listID.String()+"/items/add", body, w.token)
		requireStatus(t, rec, http.StatusOK)
		var item models.ListItem
		parseJSONResponse(t, rec, &item)
		return item
	}
	plain := add("Onions", map[string]any{})
	require.Nil(t, plain.ForMealPlanID)
	topped := add("onions", map[string]any{"for_meal_plan_id": w.meal})
	require.Equal(t, plain.ID, topped.ID)
	require.Equal(t, &w.meal, topped.ForMealPlanID, "a line for nothing takes the link")

	other := uuid.New()
	_, err := testDB.Exec(context.Background(), `INSERT INTO meal_plans (id, group_id, date, kind) VALUES ($1, $2, CURRENT_DATE + 1, 'out')`, other, w.group.ID)
	require.NoError(t, err)
	again := add("Onions", map[string]any{"for_meal_plan_id": other, "for_chore_id": w.chore})
	require.EqualValues(t, 3, again.Quantity)
	require.Equal(t, &w.meal, again.ForMealPlanID, "a line keeps the meal it is for")
	require.Equal(t, &w.chore, again.ForChoreID)

	fresh := add("Sponges", map[string]any{"for_chore_id": w.chore})
	require.Equal(t, &w.chore, fresh.ForChoreID)
	require.Equal(t, &w.chore, w.item(t, fresh.ID).ForChoreID)
}

// The batch route runs the same handlers: a create in POST /lists/ops keeps
// its links, and a replay of it answers the same.
func TestListItemLinks_ThroughListOps(t *testing.T) {
	w := newLinksWorld(t)
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	op := createItemOp(w.listID, "links-op-1", "Curry paste")
	op["body"].(map[string]any)["for_meal_plan_id"] = w.meal
	results := sendListOps(t, router, w.token, []map[string]any{op}, nil)
	require.Len(t, results, 1)
	require.Equal(t, http.StatusCreated, results[0].Status)
	id := uuid.MustParse(itemIDOf(t, results[0]))
	require.Equal(t, &w.meal, w.item(t, id).ForMealPlanID)

	replay := sendListOps(t, router, w.token, []map[string]any{op}, nil)
	require.Equal(t, id.String(), itemIDOf(t, replay[0]), "a replay is the same line")
}

// Deleting the meal or the chore keeps the line and drops the link.
func TestListItemLinks_DeletingTheThingKeepsTheLine(t *testing.T) {
	w := newLinksWorld(t)
	ctx := context.Background()
	item := &models.ListItem{ListID: w.listID, Name: "Coconut milk", Quantity: 1, Position: -1, ForMealPlanID: &w.meal, ForChoreID: &w.chore}
	require.NoError(t, newTestListRepo().CreateItem(ctx, item))
	require.Equal(t, &w.meal, item.ForMealPlanID)

	_, err := testDB.Exec(ctx, `DELETE FROM meal_plans WHERE id = $1`, w.meal)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, `DELETE FROM chores WHERE id = $1`, w.chore)
	require.NoError(t, err)
	kept := w.item(t, item.ID)
	require.Nil(t, kept.ForMealPlanID)
	require.Nil(t, kept.ForChoreID)
}

// The batch insert (the server's own "Shop for this week") keeps only the
// household's own links too.
func TestListItemLinks_CreateItems(t *testing.T) {
	w := newLinksWorld(t)
	items := []models.ListItem{
		{ListID: w.listID, Name: "Rice", Quantity: 1, Position: -1, ForMealPlanID: &w.meal},
		{ListID: w.listID, Name: "Lentils", Quantity: 1, Position: -1, ForMealPlanID: &w.otherMeal},
		{ListID: w.listID, Name: "Sponge", Quantity: 1, Position: -1, ForChoreID: &w.chore},
	}
	require.NoError(t, newTestListRepo().CreateItems(context.Background(), items))
	require.Equal(t, &w.meal, items[0].ForMealPlanID)
	require.Nil(t, items[1].ForMealPlanID)
	require.Equal(t, &w.chore, items[2].ForChoreID)
	require.Equal(t, &w.meal, w.item(t, items[0].ID).ForMealPlanID)
}
