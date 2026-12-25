package mocks

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/stretchr/testify/mock"
)

// MockFinanceRepo is a mock implementation of repositories.FinanceRepoIface.
type MockFinanceRepo struct {
	mock.Mock
}

func (m *MockFinanceRepo) CreateExpense(ctx context.Context, e *models.Expense) error {
	args := m.Called(ctx, e)
	return args.Error(0)
}

func (m *MockFinanceRepo) GetExpenseByID(ctx context.Context, id uuid.UUID) (*models.Expense, error) {
	args := m.Called(ctx, id)
	if e := args.Get(0); e != nil {
		return e.(*models.Expense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ExpenseHousehold(ctx context.Context, expenseID uuid.UUID) (*models.Group, []models.GroupMembership, error) {
	return household(m.Called(ctx, expenseID))
}

func (m *MockFinanceRepo) RecurringExpenseHousehold(ctx context.Context, id uuid.UUID) (*models.Group, []models.GroupMembership, error) {
	return household(m.Called(ctx, id))
}

func household(args mock.Arguments) (*models.Group, []models.GroupMembership, error) {
	group, _ := args.Get(0).(*models.Group)
	members, _ := args.Get(1).([]models.GroupMembership)
	return group, members, args.Error(2)
}

func (m *MockFinanceRepo) ListExpensesByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Expense, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if e := args.Get(0); e != nil {
		return e.([]models.Expense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ListAllExpensesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.Expense, error) {
	args := m.Called(ctx, groupID)
	if e := args.Get(0); e != nil {
		return e.([]models.Expense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) UpdateExpense(ctx context.Context, e *models.Expense, edit *models.ExpenseEdit) error {
	args := m.Called(ctx, e, edit)
	return args.Error(0)
}

func (m *MockFinanceRepo) DeleteExpense(ctx context.Context, id, deletedBy uuid.UUID) ([]uuid.UUID, error) {
	args := m.Called(ctx, id, deletedBy)
	receipts, _ := args.Get(0).([]uuid.UUID)
	return receipts, args.Error(1)
}

func (m *MockFinanceRepo) CreateSplit(ctx context.Context, s *models.Split) error {
	args := m.Called(ctx, s)
	return args.Error(0)
}

func (m *MockFinanceRepo) ListSplitsByExpense(ctx context.Context, expenseID uuid.UUID) ([]models.Split, error) {
	args := m.Called(ctx, expenseID)
	if s := args.Get(0); s != nil {
		return s.([]models.Split), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ListSplitsByExpenseIDs(ctx context.Context, expenseIDs []uuid.UUID) ([]models.Split, error) {
	args := m.Called(ctx, expenseIDs)
	if s := args.Get(0); s != nil {
		return s.([]models.Split), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) UpdateSplit(ctx context.Context, s *models.Split) error {
	args := m.Called(ctx, s)
	return args.Error(0)
}

func (m *MockFinanceRepo) DeleteSplit(ctx context.Context, expenseID, id uuid.UUID) error {
	args := m.Called(ctx, expenseID, id)
	return args.Error(0)
}

func (m *MockFinanceRepo) CreateSettlement(ctx context.Context, s *models.Settlement) error {
	args := m.Called(ctx, s)
	return args.Error(0)
}

func (m *MockFinanceRepo) ListSettlementsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Settlement, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if s := args.Get(0); s != nil {
		return s.([]models.Settlement), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) UpdateSettlementStatus(ctx context.Context, id uuid.UUID, status models.SettlementStatus, respondedAt time.Time) error {
	args := m.Called(ctx, id, status, respondedAt)
	return args.Error(0)
}

func (m *MockFinanceRepo) DeleteSettlement(ctx context.Context, id uuid.UUID, status models.SettlementStatus) error {
	args := m.Called(ctx, id, status)
	return args.Error(0)
}

func (m *MockFinanceRepo) CreateRecurringExpense(ctx context.Context, re *models.RecurringExpense) error {
	args := m.Called(ctx, re)
	return args.Error(0)
}

func (m *MockFinanceRepo) GetRecurringExpenseByID(ctx context.Context, id uuid.UUID) (*models.RecurringExpense, error) {
	args := m.Called(ctx, id)
	if re := args.Get(0); re != nil {
		return re.(*models.RecurringExpense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ListRecurringExpenses(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.RecurringExpense, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if re := args.Get(0); re != nil {
		return re.([]models.RecurringExpense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ListRecurringExpensesByDateRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.RecurringExpense, error) {
	args := m.Called(ctx, groupID, from, to)
	if re := args.Get(0); re != nil {
		return re.([]models.RecurringExpense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) UpdateRecurringExpense(ctx context.Context, re *models.RecurringExpense) error {
	args := m.Called(ctx, re)
	return args.Error(0)
}

func (m *MockFinanceRepo) DeleteRecurringExpense(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockFinanceRepo) GetSplitByID(ctx context.Context, id uuid.UUID) (*models.Split, error) {
	args := m.Called(ctx, id)
	if s := args.Get(0); s != nil {
		return s.(*models.Split), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) GetSettlementByID(ctx context.Context, id uuid.UUID) (*models.Settlement, error) {
	args := m.Called(ctx, id)
	if s := args.Get(0); s != nil {
		return s.(*models.Settlement), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) CreateExpenseWithSplits(ctx context.Context, e *models.Expense, splits []models.Split) error {
	args := m.Called(ctx, e, splits)
	return args.Error(0)
}

func (m *MockFinanceRepo) UpdateExpenseWithSplits(ctx context.Context, e *models.Expense, splits []models.Split, edit *models.ExpenseEdit) error {
	args := m.Called(ctx, e, splits, edit)
	return args.Error(0)
}

func (m *MockFinanceRepo) ListExpensesByDateRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.Expense, error) {
	args := m.Called(ctx, groupID, from, to)
	if re := args.Get(0); re != nil {
		return re.([]models.Expense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) GetGroupBalanceAggregates(ctx context.Context, groupID uuid.UUID) ([]models.BalanceAggregate, error) {
	args := m.Called(ctx, groupID)
	if agg := args.Get(0); agg != nil {
		return agg.([]models.BalanceAggregate), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ListExpensesInvolving(ctx context.Context, groupID, userID uuid.UUID, limit, offset int) ([]models.Expense, error) {
	args := m.Called(ctx, groupID, userID, limit, offset)
	if e := args.Get(0); e != nil {
		return e.([]models.Expense), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockFinanceRepo) ListSettlementsInvolving(ctx context.Context, groupID, userID uuid.UUID, limit, offset int) ([]models.Settlement, error) {
	args := m.Called(ctx, groupID, userID, limit, offset)
	if s := args.Get(0); s != nil {
		return s.([]models.Settlement), args.Error(1)
	}
	return nil, args.Error(1)
}

// The mock has no database to send anything ahead to.

func (m *MockFinanceRepo) CreateExpenseAhead(context.Context, uuid.UUID, *models.Expense, []models.Split) error {
	return trip.ErrWaits
}

func (m *MockFinanceRepo) DeleteExpenseAhead(context.Context, uuid.UUID, uuid.UUID) (uuid.UUID, []uuid.UUID, error) {
	return uuid.Nil, nil, trip.ErrWaits
}
