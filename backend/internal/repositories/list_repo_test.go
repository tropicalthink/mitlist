package repositories

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func TestListRepository_CreateList(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)

	list := &models.List{
		GroupID: fixedUUID(),
		Name:    "Groceries",
		Type:    "shopping",
	}

	mock.ExpectExec("INSERT INTO lists").
		WithArgs(pgxmock.AnyArg(), list.GroupID, list.Name, list.Type, pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))

	err := repo.CreateList(context.Background(), list)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, list.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_GetListByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "name", "type", "archived_at", "remind_at", "reminder_sent_at", "created_at", "updated_at"}).
		AddRow(id, fixedUUID(), "Groceries", "shopping", nil, nil, nil, fixedTime(), fixedTime())

	mock.ExpectQuery("SELECT .* FROM lists WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	list, err := repo.GetListByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, list.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_GetListByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM lists WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	list, err := repo.GetListByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, list)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_ListListsByGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	gid := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "name", "type", "archived_at", "remind_at", "reminder_sent_at", "created_at", "updated_at"}).
		AddRow(fixedUUID(), gid, "Groceries", "shopping", nil, nil, nil, fixedTime(), fixedTime())

	mock.ExpectQuery("SELECT .* FROM lists WHERE group_id = .*").
		WithArgs(gid, 50, 0).
		WillReturnRows(rows)

	lists, err := repo.ListListsByGroup(context.Background(), gid, 0, 0)
	require.NoError(t, err)
	assert.Len(t, lists, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

// A rename before 987969bd stored an empty type. Reading must not guess one:
// a to-do list read as a shopping list becomes the home screen widgets'
// default and the next rename stores the guess. db.BackfillUntypedLists
// repairs such rows from what they hold.
func TestListRepository_UntypedListReadsUntyped(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	gid, id := fixedUUID(), uuid.New()
	columns := []string{"id", "group_id", "name", "type", "archived_at", "remind_at", "reminder_sent_at", "created_at", "updated_at"}

	mock.ExpectQuery("SELECT .* FROM lists WHERE group_id = .*").
		WithArgs(gid, 50, 0).
		WillReturnRows(pgxmock.NewRows(columns).AddRow(id, gid, "Groceries", "", nil, nil, nil, fixedTime(), fixedTime()))
	lists, err := repo.ListListsByGroup(context.Background(), gid, 0, 0)
	require.NoError(t, err)
	require.Len(t, lists, 1)
	assert.Equal(t, "", lists[0].Type)

	mock.ExpectQuery("SELECT .* FROM lists WHERE id = .*").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows(columns).AddRow(id, gid, "Groceries", "", nil, nil, nil, fixedTime(), fixedTime()))
	list, err := repo.GetListByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, "", list.Type)

	mock.ExpectQuery("SELECT .* FROM lists").
		WithArgs(pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows(columns).AddRow(id, gid, "Groceries", "", nil, nil, nil, fixedTime(), fixedTime()))
	byID, err := repo.GetListsByIDs(context.Background(), []uuid.UUID{id})
	require.NoError(t, err)
	require.Len(t, byID, 1)
	assert.Equal(t, "", byID[0].Type)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_ListCardsByListIDs(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	lid := fixedUUID()
	ids := []uuid.UUID{lid}

	rows := pgxmock.NewRows([]string{"list_id", "name", "item_count"}).
		AddRow(lid, "milk", 5).
		AddRow(lid, "bread", 5)

	mock.ExpectQuery("WITH ranked AS").
		WithArgs(4, ids).
		WillReturnRows(rows)

	m, err := repo.ListCardsByListIDs(context.Background(), ids, 4)
	require.NoError(t, err)
	require.Len(t, m, 1)
	assert.Equal(t, models.ListCard{Preview: []string{"milk", "bread"}, Items: 5}, m[lid])
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_UpdateList(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("UPDATE lists SET").
		WithArgs("New Name", "todo", id).
		WillReturnRows(pgxmock.NewRows([]string{"updated_at"}).AddRow(fixedTime()))

	list := &models.List{ID: id, Name: "New Name", Type: "todo"}
	err := repo.UpdateList(context.Background(), list)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_SetListReminder(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()
	remindAt := fixedTime()

	mock.ExpectExec("UPDATE lists SET remind_at = .*, reminder_sent_at = NULL, reminder_claimed_at = NULL").
		WithArgs(&remindAt, id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	require.NoError(t, repo.SetListReminder(context.Background(), id, &remindAt))
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_ClearListReminder(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("UPDATE lists SET remind_at = .*").
		WithArgs((*time.Time)(nil), id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	require.NoError(t, repo.SetListReminder(context.Background(), id, nil))
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_HardDeleteList(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectExec("DISTINCT lia.attachment_id").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("SELECT", 1))
	mock.ExpectExec("DELETE FROM lists WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))
	photo := uuid.New()
	mock.ExpectQuery("FROM unnest").
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(photo))
	mock.ExpectCommit()

	orphans, err := repo.HardDeleteList(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, []uuid.UUID{photo}, orphans)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_CreateItem(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)

	item := &models.ListItem{
		ListID:   fixedUUID(),
		Name:     "Milk",
		Quantity: 2,
		Unit:     "liters",
		Note:     "organic",
		Checked:  false,
		Position: 1,
	}

	mock.ExpectQuery("INSERT INTO list_items").
		WithArgs(pgxmock.AnyArg(), item.ListID, item.Name, item.Quantity, item.Unit, item.Note, item.PriceCents, item.ProductID, item.StoreID, item.CanonicalItemID, item.AddedBy, item.Checked, item.Position, pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"position", "for_meal_plan_id", "for_chore_id"}).AddRow(item.Position, nil, nil))

	err := repo.CreateItem(context.Background(), item)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, item.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_GetItemByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()
	addedBy := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "list_id", "name", "quantity", "unit", "note", "price_cents", "product_id", "store_id", "added_by", "claimed_by", "checked", "position", "created_at", "updated_at", "canonical_item_id", "for_meal_plan_id", "for_chore_id", "checked_by", "ticked_by_expense_id", "generated_expense_id", "tag"}).
		AddRow(id, fixedUUID(), "Milk", 2.0, "liters", "organic", nil, nil, nil, &addedBy, nil, false, 1, fixedTime(), fixedTime(), nil, nil, nil, nil, nil, nil, int64(7))

	mock.ExpectQuery("SELECT .* FROM list_items WHERE id = .* AND deleted_at IS NULL").
		WithArgs(id).
		WillReturnRows(rows)

	item, err := repo.GetItemByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, item.ID)
	assert.Equal(t, "organic", item.Note)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_GetItemByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM list_items WHERE id = .* AND deleted_at IS NULL").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	item, err := repo.GetItemByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, item)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_ListItemsByList(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	listID := fixedUUID()
	addedBy := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "list_id", "name", "quantity", "unit", "note", "price_cents", "product_id", "store_id", "added_by", "claimed_by", "checked", "position", "created_at", "updated_at", "canonical_item_id", "for_meal_plan_id", "for_chore_id", "checked_by", "ticked_by_expense_id", "generated_expense_id", "tag"}).
		AddRow(fixedUUID(), listID, "Milk", 2.0, "liters", "", nil, nil, nil, &addedBy, nil, false, 1, fixedTime(), fixedTime(), nil, nil, nil, nil, nil, nil, int64(7))

	mock.ExpectQuery("SELECT .* FROM list_items WHERE list_id = .* AND deleted_at IS NULL").
		WithArgs(listID, (*int)(nil), 0).
		WillReturnRows(rows)

	items, err := repo.ListItemsByList(context.Background(), listID, 0, 0)
	require.NoError(t, err)
	assert.Len(t, items, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_UpdateItem(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()
	eggs := uuid.New()

	// The item's grocery link is written with it: a rename clears it.
	mock.ExpectQuery("UPDATE list_items SET .*canonical_item_id = .* RETURNING updated_at").
		WithArgs("Eggs", 12.0, "pcs", "large", pgxmock.AnyArg(), true, 2, pgxmock.AnyArg(), pgxmock.AnyArg(), &eggs, id, pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"updated_at"}).AddRow(fixedTime()))

	item := &models.ListItem{ID: id, Name: "Eggs", Quantity: 12, Unit: "pcs", Note: "large", Checked: true, Position: 2, CanonicalItemID: &eggs}
	err := repo.UpdateItem(context.Background(), item)
	require.NoError(t, err)
	assert.Equal(t, fixedTime(), item.UpdatedAt, "the answer carries the stamp the write set")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_HardDeleteItem(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM list_items WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))

	err := repo.HardDeleteItem(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_GetOpenItemByListNameUnit(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	listID := fixedUUID()
	id := uuid.New()

	rows := pgxmock.NewRows([]string{"id", "list_id", "name", "quantity", "unit", "note", "price_cents", "product_id", "store_id", "added_by", "claimed_by", "checked", "position", "created_at", "updated_at", "canonical_item_id", "for_meal_plan_id", "for_chore_id", "checked_by", "ticked_by_expense_id", "generated_expense_id", "tag"}).
		AddRow(id, listID, "Milk", 2.0, "liters", "", nil, nil, nil, nil, nil, false, 0, fixedTime(), fixedTime(), nil, nil, nil, nil, nil, nil, int64(7))

	mock.ExpectQuery("SELECT .* FROM list_items").
		WithArgs(listID, "milk", "liters").
		WillReturnRows(rows)

	item, err := repo.GetOpenItemByListNameUnit(context.Background(), listID, "milk", "liters")
	require.NoError(t, err)
	assert.Equal(t, id, item.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_SoftDeleteItem(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("UPDATE list_items SET deleted_at = .* WHERE id = ANY").
		WithArgs([]uuid.UUID{id}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	err := repo.SoftDeleteItem(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func restoreItemRows(id, listID uuid.UUID) *pgxmock.Rows {
	return pgxmock.NewRows([]string{"id", "list_id", "name", "quantity", "unit", "note", "price_cents", "product_id", "store_id", "added_by", "claimed_by", "checked", "position", "created_at", "updated_at", "canonical_item_id", "for_meal_plan_id", "for_chore_id", "checked_by", "ticked_by_expense_id", "generated_expense_id", "tag"}).
		AddRow(id, listID, "Milk", 2.0, "l", "", nil, nil, nil, nil, nil, true, 4, fixedTime(), fixedTime(), nil, nil, nil, nil, nil, nil, int64(7))
}

func TestListRepository_RestoreItem(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := uuid.New()
	listID := uuid.New()

	mock.ExpectQuery("UPDATE list_items SET deleted_at = NULL.*WHERE id = .* AND list_id = .* AND deleted_at IS NOT NULL RETURNING").
		WithArgs(id, listID).
		WillReturnRows(restoreItemRows(id, listID))

	item, restored, err := repo.RestoreItem(context.Background(), listID, id)
	require.NoError(t, err)
	assert.True(t, restored)
	assert.Equal(t, id, item.ID)
	assert.Equal(t, 4, item.Position)
	assert.True(t, item.Checked)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_RestoreItem_AlreadyActive(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := uuid.New()
	listID := uuid.New()

	mock.ExpectQuery("UPDATE list_items SET deleted_at = NULL").
		WithArgs(id, listID).
		WillReturnError(pgx.ErrNoRows)
	mock.ExpectQuery("SELECT .* FROM list_items WHERE id = .* AND list_id = .* AND deleted_at IS NULL").
		WithArgs(id, listID).
		WillReturnRows(restoreItemRows(id, listID))

	item, restored, err := repo.RestoreItem(context.Background(), listID, id)
	require.NoError(t, err)
	assert.False(t, restored)
	assert.Equal(t, id, item.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_RestoreItem_Missing(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := uuid.New()
	listID := uuid.New()

	mock.ExpectQuery("UPDATE list_items SET deleted_at = NULL").
		WithArgs(id, listID).
		WillReturnError(pgx.ErrNoRows)
	mock.ExpectQuery("SELECT .* FROM list_items").
		WithArgs(id, listID).
		WillReturnError(pgx.ErrNoRows)

	_, _, err := repo.RestoreItem(context.Background(), listID, id)
	require.ErrorIs(t, err, pgx.ErrNoRows)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_SoftDeleteItemsByList(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	listID := fixedUUID()

	a, b := uuid.New(), uuid.New()
	mock.ExpectQuery("UPDATE list_items SET deleted_at = .* WHERE list_id = .* RETURNING id").
		WithArgs(listID, true).
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(a).AddRow(b))

	deleted, err := repo.SoftDeleteItemsByList(context.Background(), listID, true)
	require.NoError(t, err)
	assert.Equal(t, []uuid.UUID{a, b}, deleted)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_GetListsByIDs(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id := fixedUUID()
	gid := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "name", "type", "archived_at", "remind_at", "reminder_sent_at", "created_at", "updated_at"}).
		AddRow(id, gid, "Groceries", "shopping", nil, nil, nil, fixedTime(), fixedTime())

	mock.ExpectQuery("SELECT .* FROM lists WHERE id = ANY").
		WithArgs([]uuid.UUID{id}).
		WillReturnRows(rows)

	lists, err := repo.GetListsByIDs(context.Background(), []uuid.UUID{id})
	require.NoError(t, err)
	require.Len(t, lists, 1)
	assert.Equal(t, "Groceries", lists[0].Name)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_ListItemsByListIDs(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	listID := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "list_id", "name", "quantity", "unit", "note", "price_cents", "product_id", "store_id", "added_by", "claimed_by", "checked", "position", "created_at", "updated_at", "canonical_item_id", "for_meal_plan_id", "for_chore_id", "checked_by", "ticked_by_expense_id", "generated_expense_id", "tag"}).
		AddRow(fixedUUID(), listID, "Milk", 1.0, "", "", nil, nil, nil, nil, nil, false, 0, fixedTime(), fixedTime(), nil, nil, nil, nil, nil, nil, int64(7))

	mock.ExpectQuery("SELECT .* FROM list_items WHERE list_id = ANY").
		WithArgs([]uuid.UUID{listID}).
		WillReturnRows(rows)

	itemsByList, err := repo.ListItemsByListIDs(context.Background(), []uuid.UUID{listID})
	require.NoError(t, err)
	require.Len(t, itemsByList[listID], 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_BulkMarkItemsChecked(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	userID := fixedUUID()
	itemID := fixedUUID()

	listID := uuid.New()
	groupID := uuid.New()

	mock.ExpectQuery("UPDATE list_items li").
		WithArgs(userID, []uuid.UUID{itemID}, nil).
		WillReturnRows(pgxmock.NewRows([]string{"id", "list_id", "group_id"}).AddRow(itemID, listID, groupID))

	refs, err := repo.BulkMarkItemsChecked(context.Background(), userID, []uuid.UUID{itemID})
	require.NoError(t, err)
	assert.Equal(t, []CheckedItemRef{{ItemID: itemID, ListID: listID, GroupID: groupID}}, refs)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_CreateItems(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	listID := fixedUUID()

	mock.ExpectQuery("INSERT INTO list_items").
		WithArgs(pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"id", "position", "for_meal_plan_id", "for_chore_id"}))

	err := repo.CreateItems(context.Background(), []models.ListItem{
		{ListID: listID, Name: "Milk", Quantity: 1},
		{ListID: listID, Name: "Eggs", Quantity: 6},
	})
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_CreateItems_CarriesCanonicalItemID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	listID := fixedUUID()
	canonicalID := uuid.MustParse("33333333-3333-3333-3333-333333333333")

	mock.ExpectQuery("INSERT INTO list_items .*canonical_item_id.*SELECT .*canonical_item_id").
		WithArgs(
			pgxmock.AnyArg(),                // now
			pgxmock.AnyArg(),                // ids
			pgxmock.AnyArg(),                // listIDs
			pgxmock.AnyArg(),                // names
			pgxmock.AnyArg(),                // quantities
			pgxmock.AnyArg(),                // units
			pgxmock.AnyArg(),                // notes
			pgxmock.AnyArg(),                // priceCents
			pgxmock.AnyArg(),                // productIDs
			pgxmock.AnyArg(),                // storeIDs
			pgxmock.AnyArg(),                // addedBy
			pgxmock.AnyArg(),                // checked
			pgxmock.AnyArg(),                // positions
			[]*uuid.UUID{&canonicalID, nil}, // canonicalItemIDs
			[]*uuid.UUID{nil, nil},          // forMealPlanIDs
			[]*uuid.UUID{nil, nil},          // forChoreIDs
		).
		WillReturnRows(pgxmock.NewRows([]string{"id", "position", "for_meal_plan_id", "for_chore_id"}))

	err := repo.CreateItems(context.Background(), []models.ListItem{
		{ListID: listID, Name: "Milk", Quantity: 1, CanonicalItemID: &canonicalID},
		{ListID: listID, Name: "Eggs", Quantity: 6},
	})
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestListRepository_BatchUpdateItemPositions(t *testing.T) {
	mock := newMockDB(t)
	repo := NewListRepository(mock)
	id1 := fixedUUID()
	id2 := uuid.New()

	mock.ExpectExec("UPDATE list_items AS li").
		WithArgs([]uuid.UUID{id1, id2}, []int32{0, 1}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 2))

	err := repo.BatchUpdateItemPositions(context.Background(), []models.ListItem{
		{ID: id1, Position: 0},
		{ID: id2, Position: 1},
	})
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}
