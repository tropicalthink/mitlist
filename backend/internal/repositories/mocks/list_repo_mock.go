package mocks

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/stretchr/testify/mock"
)

// MockListRepo is a mock implementation of repositories.ListRepo.
type MockListRepo struct {
	mock.Mock
}

func (m *MockListRepo) CreateList(ctx context.Context, list *models.List) error {
	args := m.Called(ctx, list)
	return args.Error(0)
}

func (m *MockListRepo) GetListByID(ctx context.Context, id uuid.UUID) (*models.List, error) {
	args := m.Called(ctx, id)
	if l := args.Get(0); l != nil {
		return l.(*models.List), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) GetListsByIDs(ctx context.Context, ids []uuid.UUID) ([]models.List, error) {
	args := m.Called(ctx, ids)
	if l := args.Get(0); l != nil {
		return l.([]models.List), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) ListListsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.List, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if l := args.Get(0); l != nil {
		return l.([]models.List), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) ListCardsByListIDs(ctx context.Context, listIDs []uuid.UUID, perList int) (map[uuid.UUID]models.ListCard, error) {
	args := m.Called(ctx, listIDs, perList)
	if v := args.Get(0); v != nil {
		return v.(map[uuid.UUID]models.ListCard), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) UpdateList(ctx context.Context, list *models.List) error {
	args := m.Called(ctx, list)
	return args.Error(0)
}

func (m *MockListRepo) SetListReminder(ctx context.Context, id uuid.UUID, remindAt *time.Time) error {
	args := m.Called(ctx, id, remindAt)
	return args.Error(0)
}

func (m *MockListRepo) HardDeleteList(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error) {
	args := m.Called(ctx, id)
	ids, _ := args.Get(0).([]uuid.UUID)
	return ids, args.Error(1)
}

func (m *MockListRepo) CreateItem(ctx context.Context, item *models.ListItem) error {
	args := m.Called(ctx, item)
	return args.Error(0)
}

func (m *MockListRepo) CreateItems(ctx context.Context, items []models.ListItem) error {
	args := m.Called(ctx, items)
	return args.Error(0)
}

func (m *MockListRepo) BulkMarkItemsChecked(ctx context.Context, userID uuid.UUID, itemIDs []uuid.UUID) ([]repositories.CheckedItemRef, error) {
	args := m.Called(ctx, userID, itemIDs)
	refs, _ := args.Get(0).([]repositories.CheckedItemRef)
	return refs, args.Error(1)
}

func (m *MockListRepo) GetItemByID(ctx context.Context, id uuid.UUID) (*models.ListItem, error) {
	args := m.Called(ctx, id)
	if i := args.Get(0); i != nil {
		return i.(*models.ListItem), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) GetItemEvenDeleted(ctx context.Context, id uuid.UUID) (*models.ListItem, error) {
	args := m.Called(ctx, id)
	if i := args.Get(0); i != nil {
		return i.(*models.ListItem), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) GetOpenItemByListNameUnit(ctx context.Context, listID uuid.UUID, name, unit string) (*models.ListItem, error) {
	args := m.Called(ctx, listID, name, unit)
	if i := args.Get(0); i != nil {
		return i.(*models.ListItem), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) UpdateItemFields(ctx context.Context, before, after *models.ListItem) error {
	args := m.Called(ctx, before, after)
	return args.Error(0)
}

// AddAmountByName runs check on add (a line made from it) before answering.
func (m *MockListRepo) AddAmountByName(ctx context.Context, add *models.ListItem, check func(*models.ListItem) error) (*models.ListItem, bool, error) {
	args := m.Called(ctx, add)
	if err := check(add); err != nil {
		return nil, false, err
	}
	if i := args.Get(0); i != nil {
		return i.(*models.ListItem), args.Bool(1), args.Error(2)
	}
	return nil, args.Bool(1), args.Error(2)
}

// AddAmounts runs check on each add (as a line made from it) before answering.
func (m *MockListRepo) AddAmounts(ctx context.Context, batch, userID, listID uuid.UUID, adds []models.ListItem, _ repositories.GroceryWords, check func(*models.ListItem) error) ([]repositories.AddedAmount, bool, error) {
	args := m.Called(ctx, listID, adds)
	for i := range adds {
		if err := check(&adds[i]); err != nil {
			return nil, false, err
		}
	}
	added, _ := args.Get(0).([]repositories.AddedAmount)
	return added, args.Bool(1), args.Error(2)
}

// RemoveAmountByName asks may with the list GetListByID is told to answer.
func (m *MockListRepo) RemoveAmountByName(ctx context.Context, listID uuid.UUID, name, unit string, amount float64, may func(*models.List) error) (*models.ListItem, bool, error) {
	list, err := m.GetListByID(ctx, listID)
	if err != nil {
		return nil, false, err
	}
	if err := may(list); err != nil {
		return nil, false, err
	}
	args := m.Called(ctx, listID, name, unit, amount)
	if i := args.Get(0); i != nil {
		return i.(*models.ListItem), args.Bool(1), args.Error(2)
	}
	return nil, args.Bool(1), args.Error(2)
}

func (m *MockListRepo) ListItemsByList(ctx context.Context, listID uuid.UUID, limit, offset int) ([]models.ListItem, error) {
	args := m.Called(ctx, listID, limit, offset)
	if i := args.Get(0); i != nil {
		return i.([]models.ListItem), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) ListStates(ctx context.Context, groupID uuid.UUID, limit int) (map[uuid.UUID]repositories.ListState, error) {
	args := m.Called(ctx, groupID, limit)
	states, _ := args.Get(0).(map[uuid.UUID]repositories.ListState)
	return states, args.Error(1)
}

func (m *MockListRepo) ListItemsByListIDs(ctx context.Context, listIDs []uuid.UUID) (map[uuid.UUID][]models.ListItem, error) {
	args := m.Called(ctx, listIDs)
	if i := args.Get(0); i != nil {
		return i.(map[uuid.UUID][]models.ListItem), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) OpenItemsOfNewestLists(ctx context.Context, groupID uuid.UUID, newest, window, show int) (map[uuid.UUID]models.OpenListItems, error) {
	args := m.Called(ctx, groupID, newest, window, show)
	if i := args.Get(0); i != nil {
		return i.(map[uuid.UUID]models.OpenListItems), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) UpdateItem(ctx context.Context, item *models.ListItem) error {
	args := m.Called(ctx, item)
	return args.Error(0)
}

func (m *MockListRepo) HardDeleteItem(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockListRepo) SoftDeleteItem(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockListRepo) SoftDeleteItemsByList(ctx context.Context, listID uuid.UUID, onlyChecked bool) ([]uuid.UUID, error) {
	args := m.Called(ctx, listID, onlyChecked)
	ids, _ := args.Get(0).([]uuid.UUID)
	return ids, args.Error(1)
}

func (m *MockListRepo) RestoreItem(ctx context.Context, listID, id uuid.UUID) (*models.ListItem, bool, error) {
	args := m.Called(ctx, listID, id)
	if i := args.Get(0); i != nil {
		return i.(*models.ListItem), args.Bool(1), args.Error(2)
	}
	return nil, args.Bool(1), args.Error(2)
}

func (m *MockListRepo) BatchUpdateItemPositions(ctx context.Context, items []models.ListItem) error {
	args := m.Called(ctx, items)
	return args.Error(0)
}

func (m *MockListRepo) CreateShoppingLocation(ctx context.Context, location *models.ShoppingLocation) error {
	args := m.Called(ctx, location)
	return args.Error(0)
}

func (m *MockListRepo) ListShoppingLocationsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ShoppingLocation, error) {
	args := m.Called(ctx, groupID)
	if v := args.Get(0); v != nil {
		return v.([]models.ShoppingLocation), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) CreateProduct(ctx context.Context, product *models.Product) error {
	args := m.Called(ctx, product)
	return args.Error(0)
}

func (m *MockListRepo) ListProductsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.Product, error) {
	args := m.Called(ctx, groupID)
	if v := args.Get(0); v != nil {
		return v.([]models.Product), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) SearchProducts(ctx context.Context, groupID uuid.UUID, query string, limit int) ([]models.Product, error) {
	args := m.Called(ctx, groupID, query, limit)
	if v := args.Get(0); v != nil {
		return v.([]models.Product), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockListRepo) ClaimItem(ctx context.Context, listID, itemID uuid.UUID, userID uuid.UUID) error {
	args := m.Called(ctx, listID, itemID, userID)
	return args.Error(0)
}

func (m *MockListRepo) SetListArchived(ctx context.Context, id, actorID uuid.UUID, archived bool) error {
	args := m.Called(ctx, id, actorID, archived)
	return args.Error(0)
}

func (m *MockListRepo) UnclaimItem(ctx context.Context, listID, id, actorID uuid.UUID) error {
	args := m.Called(ctx, listID, id, actorID)
	return args.Error(0)
}

func (m *MockListRepo) CostSummary(ctx context.Context, listID uuid.UUID) (int, int, map[uuid.UUID]int, error) {
	args := m.Called(ctx, listID)
	return args.Int(0), args.Int(1), args.Get(2).(map[uuid.UUID]int), args.Error(3)
}

// ChangeItemsAhead has no database to send anything to.
func (m *MockListRepo) ChangeItemsAhead(context.Context, uuid.UUID, []*repositories.ItemChange, ...trip.Statement) (map[uuid.UUID]models.List, error) {
	return nil, trip.ErrWaits
}

// CreateListWithItems is an expected CreateList and a CreateItem per item.
func (m *MockListRepo) CreateListWithItems(ctx context.Context, list *models.List, items []models.ListItem) error {
	if err := m.CreateList(ctx, list); err != nil {
		return err
	}
	for i := range items {
		if err := m.CreateItem(ctx, &items[i]); err != nil {
			return err
		}
	}
	return nil
}
