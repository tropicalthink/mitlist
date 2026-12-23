package services

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
	"github.com/mitlist-app/mitlist/internal/sse"
)

func validUser() *models.User {
	return &models.User{
		ID:         uuid.New(),
		Email:      "test@example.com",
		FirstName:  "Test",
		LastName:   "User",
		IsActive:   true,
		IsVerified: true,
	}
}

func TestListService_CreateList(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("CreateList", ctx, mock.AnythingOfType("*models.List")).Return(nil)

		list := &models.List{GroupID: groupID, Name: "Shopping"}
		err := svc.CreateList(ctx, user, list)
		require.NoError(t, err)
	})

	t.Run("inactive user", func(t *testing.T) {
		svc := NewListService(nil, nil)
		inactive := &models.User{IsActive: false, IsVerified: true}
		err := svc.CreateList(ctx, inactive, &models.List{})
		require.Error(t, err)
		assert.IsType(t, &api.PermissionDeniedError{}, err)
	})

	t.Run("missing name", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(nil, groupRepo)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

		err := svc.CreateList(ctx, user, &models.List{GroupID: groupID, Name: ""})
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestListService_GetList(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

		l, err := svc.GetList(ctx, user, listID)
		require.NoError(t, err)
		assert.Equal(t, listID, l.ID)
	})

	t.Run("not found", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		svc := NewListService(listRepo, nil)

		listRepo.On("GetListByID", ctx, listID).Return(nil, pgx.ErrNoRows)

		_, err := svc.GetList(ctx, user, listID)
		require.Error(t, err)
		assert.IsType(t, &api.NotFoundError{}, err)
	})
}

func TestListService_ListLists(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		lid := uuid.New()
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("ListListsByGroup", ctx, groupID, 10, 0).Return([]models.List{{ID: lid}}, nil)
		listRepo.On("ListCardsByListIDs", ctx, []uuid.UUID{lid}, listHubPreviewLines).
			Return(map[uuid.UUID]models.ListCard{lid: {Preview: []string{"milk", "eggs"}, Items: 7}}, nil)

		lists, err := svc.ListLists(ctx, user, groupID, 10, 0)
		require.NoError(t, err)
		require.Len(t, lists, 1)
		assert.Equal(t, []string{"milk", "eggs"}, lists[0].ItemPreview)
		require.NotNil(t, lists[0].ItemCount)
		assert.Equal(t, 7, *lists[0].ItemCount)
	})
}

func TestListService_UpdateList(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID, Name: "Old"}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("UpdateList", ctx, mock.AnythingOfType("*models.List")).Return(nil)

		listType := "shopping"
		l, err := svc.UpdateList(ctx, user, listID, "New", &listType)
		require.NoError(t, err)
		assert.Equal(t, "New", l.Name)
	})
}

func TestListService_SetListReminder(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("schedules a future reminder", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)
		remindAt := time.Now().Add(2 * time.Hour)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID, Name: "Groceries"}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("SetListReminder", ctx, listID, mock.AnythingOfType("*time.Time")).Return(nil)

		l, err := svc.SetListReminder(ctx, user, listID, &remindAt)
		require.NoError(t, err)
		require.NotNil(t, l.RemindAt)
		assert.Equal(t, remindAt.UTC(), *l.RemindAt)
		assert.Nil(t, l.ReminderSentAt)
		listRepo.AssertExpectations(t)
	})

	t.Run("keeps a time that passed while it was queued", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)
		past := time.Now().Add(-time.Minute)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("SetListReminder", ctx, listID, mock.AnythingOfType("*time.Time")).Return(nil)

		l, err := svc.SetListReminder(ctx, user, listID, &past)
		require.NoError(t, err)
		require.NotNil(t, l.RemindAt)
		assert.Equal(t, past.UTC(), *l.RemindAt)
		listRepo.AssertExpectations(t)
	})

	t.Run("clears with nil", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)
		existing := time.Now().Add(time.Hour)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID, RemindAt: &existing}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("SetListReminder", ctx, listID, (*time.Time)(nil)).Return(nil)

		l, err := svc.SetListReminder(ctx, user, listID, nil)
		require.NoError(t, err)
		assert.Nil(t, l.RemindAt)
		listRepo.AssertExpectations(t)
	})

	t.Run("requires membership", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)
		remindAt := time.Now().Add(time.Hour)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(nil, pgx.ErrNoRows)

		_, err := svc.SetListReminder(ctx, user, listID, &remindAt)
		require.Error(t, err)
		listRepo.AssertNotCalled(t, "SetListReminder", mock.Anything, mock.Anything, mock.Anything)
	})
}

func TestListService_DeleteList(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("HardDeleteList", ctx, listID).Return(nil, nil)

		err := svc.DeleteList(ctx, user, listID)
		require.NoError(t, err)
	})
}

func TestListService_CreateItem(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("CreateItem", ctx, mock.AnythingOfType("*models.ListItem")).Return(nil)

		item := &models.ListItem{ListID: listID, Name: "Milk"}
		err := svc.CreateItem(ctx, user, item)
		require.NoError(t, err)
	})

	t.Run("missing item name", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

		item := &models.ListItem{ListID: listID, Name: ""}
		err := svc.CreateItem(ctx, user, item)
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestListService_GetItem(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	itemID := uuid.New()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetItemByID", ctx, itemID).Return(&models.ListItem{ID: itemID, ListID: listID}, nil)
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

		item, err := svc.GetItem(ctx, user, itemID)
		require.NoError(t, err)
		assert.Equal(t, itemID, item.ID)
	})
}

func TestListService_UpdateItem(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	itemID := uuid.New()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetItemByID", ctx, itemID).Return(&models.ListItem{ID: itemID, ListID: listID}, nil)
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("UpdateItemFields", ctx, mock.AnythingOfType("*models.ListItem"), mock.AnythingOfType("*models.ListItem")).Return(nil)

		item, err := svc.PatchItem(ctx, user, itemID, func(item *models.ListItem) error {
			item.Name, item.Quantity = "Updated", 1
			return nil
		})
		require.NoError(t, err)
		assert.Equal(t, "Updated", item.Name)
		assert.Equal(t, listID, item.ListID)
	})
}

func TestListService_DeleteItem(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	itemID := uuid.New()
	listID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetItemByID", ctx, itemID).Return(&models.ListItem{ID: itemID, ListID: listID}, nil)
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("SoftDeleteItem", ctx, itemID).Return(nil)

		err := svc.DeleteItem(ctx, user, itemID)
		require.NoError(t, err)
	})
}

func TestListService_RestoreItem(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	itemID := uuid.New()
	listID := uuid.New()
	groupID := uuid.New()

	var events func() []recordedEvent
	setup := func() (*mocks.MockListRepo, *mocks.MockGroupRepo, *ListService) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)
		var hub *sse.Hub
		hub, events = recordEvents(t)
		svc.SetHub(hub)
		return listRepo, groupRepo, svc
	}

	t.Run("restores a deleted item", func(t *testing.T) {
		listRepo, groupRepo, svc := setup()
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("RestoreItem", ctx, listID, itemID).Return(&models.ListItem{ID: itemID, ListID: listID, Name: "Milk", Position: 3, Checked: true}, true, nil)

		item, err := svc.RestoreItem(ctx, user, listID, itemID)
		require.NoError(t, err)
		assert.Equal(t, itemID, item.ID)
		assert.Equal(t, 3, item.Position)
		assert.True(t, item.Checked)
		assert.Equal(t, []recordedEvent{{
			Type: "list:item_created", GroupID: groupID.String(),
			Payload: map[string]string{"list_id": listID.String(), "item_id": itemID.String()},
		}}, events())
	})

	t.Run("an item that is not deleted comes back unchanged", func(t *testing.T) {
		listRepo, groupRepo, svc := setup()
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("RestoreItem", ctx, listID, itemID).Return(&models.ListItem{ID: itemID, ListID: listID}, false, nil)

		item, err := svc.RestoreItem(ctx, user, listID, itemID)
		require.NoError(t, err)
		assert.Equal(t, itemID, item.ID)
		assert.Empty(t, events(), "nothing changed, nothing to announce")
	})

	t.Run("unknown item is not found", func(t *testing.T) {
		listRepo, groupRepo, svc := setup()
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("RestoreItem", ctx, listID, itemID).Return(nil, false, pgx.ErrNoRows)

		_, err := svc.RestoreItem(ctx, user, listID, itemID)
		require.Error(t, err)
		assert.IsType(t, &api.NotFoundError{}, err)
	})

	t.Run("unknown list is not found", func(t *testing.T) {
		listRepo, _, svc := setup()
		listRepo.On("GetListByID", ctx, listID).Return(nil, pgx.ErrNoRows)

		_, err := svc.RestoreItem(ctx, user, listID, itemID)
		require.Error(t, err)
		assert.IsType(t, &api.NotFoundError{}, err)
		listRepo.AssertNotCalled(t, "RestoreItem", mock.Anything, mock.Anything, mock.Anything)
	})

	t.Run("non-member cannot restore", func(t *testing.T) {
		listRepo, groupRepo, svc := setup()
		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(nil, pgx.ErrNoRows)

		_, err := svc.RestoreItem(ctx, user, listID, itemID)
		require.Error(t, err)
		listRepo.AssertNotCalled(t, "RestoreItem", mock.Anything, mock.Anything, mock.Anything)
	})

	t.Run("inactive user", func(t *testing.T) {
		svc := NewListService(nil, nil)
		_, err := svc.RestoreItem(ctx, &models.User{IsActive: false, IsVerified: true}, listID, itemID)
		require.Error(t, err)
		assert.IsType(t, &api.PermissionDeniedError{}, err)
	})
}

func TestListService_ClearItems(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	cleared := []uuid.UUID{uuid.New(), uuid.New()}
	listRepo.On("SoftDeleteItemsByList", ctx, listID, true).Return(cleared, nil)

	deleted, err := svc.ClearItems(ctx, user, listID, true)
	require.NoError(t, err)
	assert.Equal(t, cleared, deleted)
}

func TestListService_AddItemAmount_IncrementsExisting(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	itemID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(add *models.ListItem) bool {
		return add.ListID == listID && add.Name == "Milk" && add.Unit == "L" && add.Quantity == 3 && add.Note == "whole"
	})).Return(&models.ListItem{
		ID: itemID, ListID: listID, Name: "Milk", Quantity: 5, Unit: "L", Note: "whole",
	}, false, nil)

	item, err := svc.AddItemAmount(ctx, user, listID, " Milk ", 3, " L ", " whole ", nil, models.ListItemLinks{})
	require.NoError(t, err)
	assert.Equal(t, 5.0, item.Quantity)
}

func TestListService_AddItemAmount_CreatesWhenMissing(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	// A line made from it credits the adder.
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.ListID == listID && item.Name == "Milk" && item.Quantity == 2 &&
			item.AddedBy != nil && *item.AddedBy == user.ID
	})).Return(&models.ListItem{ListID: listID, Name: "Milk", Quantity: 2, AddedBy: &user.ID}, true, nil)

	item, err := svc.AddItemAmount(ctx, user, listID, "Milk", 2, "", "", nil, models.ListItemLinks{})
	require.NoError(t, err)
	assert.Equal(t, "Milk", item.Name)
	require.NotNil(t, item.AddedBy, "an add-amount create must credit the adder like a plain create")
	assert.Equal(t, user.ID, *item.AddedBy)
}

func TestListService_RemoveItemAmount_DecrementsOrDeletes(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	itemID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("RemoveAmountByName", ctx, listID, "Milk", "", 2.0).Return(&models.ListItem{
		ID: itemID, ListID: listID, Name: "Milk", Quantity: 2,
	}, true, nil)

	item, removed, err := svc.RemoveItemAmount(ctx, user, listID, "Milk", 2, "")
	require.NoError(t, err)
	assert.True(t, removed)
	assert.Equal(t, itemID, item.ID)
}

func TestListService_ReorderItems(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	item1 := uuid.New()
	item2 := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("ListItemsByList", ctx, listID, 10000, 0).Return([]models.ListItem{
			{ID: item1}, {ID: item2},
		}, nil)
		listRepo.On("BatchUpdateItemPositions", ctx, mock.AnythingOfType("[]models.ListItem")).Return(nil)

		err := svc.ReorderItems(ctx, user, listID, []uuid.UUID{item2, item1})
		require.NoError(t, err)
	})

	// A reorder queued offline can name an item a housemate deleted since.
	// The rest of the order still applies; the missing item is skipped.
	t.Run("an item no longer in the list is skipped", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewListService(listRepo, groupRepo)

		listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("ListItemsByList", ctx, listID, 10000, 0).Return([]models.ListItem{{ID: item1}}, nil)
		listRepo.On("BatchUpdateItemPositions", ctx, []models.ListItem{{ID: item1, Position: 0}}).Return(nil)

		err := svc.ReorderItems(ctx, user, listID, []uuid.UUID{item2, item1})
		require.NoError(t, err)
		listRepo.AssertExpectations(t)
	})
}

func TestListService_BulkCompleteItems(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	itemIDs := []uuid.UUID{uuid.New(), uuid.New()}

	listRepo := new(mocks.MockListRepo)
	svc := NewListService(listRepo, nil)
	hub, events := recordEvents(t)
	svc.SetHub(hub)
	home, cottage := uuid.New(), uuid.New()
	homeList, cottageList := uuid.New(), uuid.New()

	listRepo.On("BulkMarkItemsChecked", ctx, user.ID, itemIDs).Return([]repositories.CheckedItemRef{
		{ItemID: itemIDs[0], ListID: homeList, GroupID: home},
		{ItemID: itemIDs[1], ListID: cottageList, GroupID: cottage},
	}, nil)

	count, err := svc.BulkCompleteItems(ctx, user, itemIDs)
	require.NoError(t, err)
	assert.Equal(t, 2, count)
	// Each household hears about its own ticked rows (widgets refresh on it).
	assert.Equal(t, []recordedEvent{
		{Type: "list:item_updated", GroupID: home.String(), Payload: map[string]string{"list_id": homeList.String(), "item_id": itemIDs[0].String()}},
		{Type: "list:item_updated", GroupID: cottage.String(), Payload: map[string]string{"list_id": cottageList.String(), "item_id": itemIDs[1].String()}},
	}, events())
	listRepo.AssertNotCalled(t, "GetItemByID", ctx, mock.Anything)
	listRepo.AssertNotCalled(t, "UpdateItem", ctx, mock.Anything)
}

func TestListService_GetShoppingTrip_BatchesListAndItemQueries(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()
	listID1 := uuid.New()
	listID2 := uuid.New()
	listIDs := []uuid.UUID{listID1, listID2}

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	lists := []models.List{
		{ID: listID1, GroupID: groupID, Name: "Groceries"},
		{ID: listID2, GroupID: groupID, Name: "Hardware"},
	}
	itemsByList := map[uuid.UUID][]models.ListItem{
		listID1: {{ID: uuid.New(), ListID: listID1, Name: "Milk"}},
		listID2: {{ID: uuid.New(), ListID: listID2, Name: "Screws"}},
	}

	listRepo.On("GetListsByIDs", ctx, listIDs).Return(lists, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("ListItemsByListIDs", ctx, listIDs).Return(itemsByList, nil)

	result, err := svc.GetShoppingTrip(ctx, user, listIDs)
	require.NoError(t, err)
	require.Len(t, result, 2)
	assert.Equal(t, "Groceries", result[0].ListName)
	assert.Equal(t, "Milk", result[0].Items[0].Name)
	assert.Equal(t, "Hardware", result[1].ListName)

	listRepo.AssertNotCalled(t, "GetListByID", ctx, mock.Anything)
	listRepo.AssertNotCalled(t, "ListItemsByList", ctx, mock.Anything, mock.Anything, mock.Anything)
}

func TestListService_AddItemsBatch_SingleListFetch(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	existingID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("ListItemsByList", ctx, listID, 0, 0).Return([]models.ListItem{
		{ID: existingID, ListID: listID, Name: "Milk", Unit: "L", Quantity: 1},
	}, nil)
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Milk" && item.Unit == "L" && item.Quantity == 2
	})).Return(&models.ListItem{ID: existingID, ListID: listID, Name: "Milk", Unit: "L", Quantity: 3}, false, nil)
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Eggs" && item.Quantity == 6
	})).Return(&models.ListItem{ID: uuid.New(), ListID: listID, Name: "Eggs", Quantity: 6}, true, nil)

	items, err := svc.AddItemsBatch(ctx, user, listID, []ListItemAmountInput{
		{Name: "Milk", Amount: 2, Unit: "L"},
		{Name: "Eggs", Amount: 6, Unit: ""},
	})
	require.NoError(t, err)
	require.Len(t, items, 2)
	listRepo.AssertNumberOfCalls(t, "GetListByID", 1)
	listRepo.AssertNotCalled(t, "GetOpenItemByListNameUnit", ctx, mock.Anything, mock.Anything, mock.Anything, mock.Anything)
}

// A recipe's "onion " tops up the list's open "Onion" row, and a row checked
// off last trip comes back with the new amount instead of last week's plus it.
// A batch add (a recipe, a meal plan) tops up an item someone wrote a note
// on without replacing the note; a line with no note takes the one sent.
func TestListService_AddItemsBatch_KeepsANoteSomeoneWrote(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	milkID := uuid.New()
	eggsID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("ListItemsByList", ctx, listID, 0, 0).Return([]models.ListItem{
		{ID: milkID, ListID: listID, Name: "Milk", Quantity: 1, Note: "the oat one"},
		{ID: eggsID, ListID: listID, Name: "Eggs", Quantity: 1},
	}, nil)
	// The repository tops up in place and keeps a note someone wrote (the
	// SQL is held by TestList_BatchTopUpKeepsNoteAndLink); the recipe's note
	// is offered for a line without one.
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Milk" && item.Note == "From the recipe: Pancakes"
	})).Return(&models.ListItem{ID: milkID, ListID: listID, Name: "Milk", Quantity: 2, Note: "the oat one"}, false, nil)
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Eggs" && item.Note == "From the recipe: Pancakes"
	})).Return(&models.ListItem{ID: eggsID, ListID: listID, Name: "Eggs", Quantity: 3, Note: "From the recipe: Pancakes"}, false, nil)

	items, err := svc.AddItemsBatch(ctx, user, listID, []ListItemAmountInput{
		{Name: "Milk", Amount: 1, Note: "From the recipe: Pancakes"},
		{Name: "Eggs", Amount: 2, Note: "From the recipe: Pancakes"},
	})
	require.NoError(t, err)
	require.Len(t, items, 2)
	assert.Equal(t, "the oat one", items[0].Note)
	assert.Equal(t, "From the recipe: Pancakes", items[1].Note)
}

// A batch add that tops up a line without a grocery link links it; a line
// with its own link keeps it.
func TestListService_AddItemsBatch_TopUpLinksALineWithoutOne(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	milkLink := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("ListItemsByList", ctx, listID, 0, 0).Return([]models.ListItem{
		{ID: uuid.New(), ListID: listID, Name: "Milk", Quantity: 1, CanonicalItemID: &milkLink},
		{ID: uuid.New(), ListID: listID, Name: "Eggs", Quantity: 1},
	}, nil)
	eggsLink := uuid.New()
	// The repository links only a line without a link (SQL held by
	// TestList_BatchTopUpKeepsNoteAndLink); the link asked for is offered.
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Milk" && item.CanonicalItemID == &eggsLink
	})).Return(&models.ListItem{ListID: listID, Name: "Milk", Quantity: 2, CanonicalItemID: &milkLink}, false, nil)
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Eggs" && item.CanonicalItemID == &eggsLink
	})).Return(&models.ListItem{ListID: listID, Name: "Eggs", Quantity: 3, CanonicalItemID: &eggsLink}, false, nil)

	items, err := svc.AddItemsBatch(ctx, user, listID, []ListItemAmountInput{
		{Name: "Milk", Amount: 1, CanonicalItemID: &eggsLink},
		{Name: "Eggs", Amount: 2, CanonicalItemID: &eggsLink},
	})
	require.NoError(t, err)
	require.Len(t, items, 2)
	assert.Equal(t, &milkLink, items[0].CanonicalItemID)
	assert.Equal(t, &eggsLink, items[1].CanonicalItemID)
}

func TestListService_AddItemsBatch_MergesByNormalisedNameAndRestoresChecked(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	listID := uuid.New()
	groupID := uuid.New()
	onionID := uuid.New()
	milkID := uuid.New()

	listRepo := new(mocks.MockListRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewListService(listRepo, groupRepo)

	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("ListItemsByList", ctx, listID, 0, 0).Return([]models.ListItem{
		{ID: onionID, ListID: listID, Name: "Onion", Quantity: 1},
		{ID: milkID, ListID: listID, Name: "Milk", Unit: "L", Quantity: 4, Checked: true},
	}, nil)
	listRepo.On("AddAmountByName", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "onion" && item.Quantity == 2
	})).Return(&models.ListItem{ID: onionID, ListID: listID, Name: "Onion", Quantity: 3}, false, nil)
	listRepo.On("UpdateItemFields", ctx, mock.Anything, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.ID == milkID && item.Quantity == 1 && !item.Checked
	})).Return(nil)

	items, err := svc.AddItemsBatch(ctx, user, listID, []ListItemAmountInput{
		{Name: "onion ", Amount: 2},
		{Name: "milk", Amount: 1, Unit: "l"},
	})
	require.NoError(t, err)
	require.Len(t, items, 2)
	listRepo.AssertNotCalled(t, "CreateItem", ctx, mock.Anything)
}
