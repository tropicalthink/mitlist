package repositories

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// expectHousehold is the household held while money is written, nobody in it
// a merged guest.
func expectHousehold(mock pgxmock.PgxPoolIface) {
	mock.ExpectQuery("FROM groups WHERE id = .* FOR SHARE").WithArgs(pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"held"}).AddRow(1))
	mock.ExpectExec("merged_into IS NOT NULL").WithArgs(pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("SELECT", 1))
}

func TestFinanceRepo_CreateExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)

	e := &models.Expense{
		GroupID:     fixedUUID(),
		PayerID:     fixedUUID(),
		Amount:      1000,
		BaseAmount:  1000,
		FxRate:      1,
		Description: "Dinner",
		Category:    "food",
		Currency:    "USD",
		Date:        fixedTime(),
	}

	mock.ExpectExec("INSERT INTO expenses").
		WithArgs(pgxmock.AnyArg(), e.GroupID, e.PayerID, e.Amount, e.BaseAmount, e.FxRate, e.Description, e.Category, e.Currency, e.Notes, e.Date, pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))

	err := repo.CreateExpense(context.Background(), e)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, e.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetExpenseByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "payer_id", "amount", "base_amount", "fx_rate", "description", "category", "currency", "notes", "date", "created_at", "updated_at", "created_by"}).
		AddRow(id, fixedUUID(), fixedUUID(), 1000, int64(1000), 1.0, "Dinner", "food", "USD", "", fixedTime(), fixedTime(), fixedTime(), (*uuid.UUID)(nil))

	mock.ExpectQuery("SELECT .* FROM expenses WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	expense, err := repo.GetExpenseByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, expense.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetExpenseByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM expenses WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	expense, err := repo.GetExpenseByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, expense)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_ListExpensesByGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	gid := fixedUUID()

	// created_by: who added an expense someone else paid (D-82), so the app
	// can offer them Delete.
	creator := uuid.New()
	cols := []string{"id", "group_id", "payer_id", "amount", "base_amount", "fx_rate", "description", "category", "currency", "notes", "date", "created_at", "updated_at", "created_by"}
	rows := pgxmock.NewRows(cols).AddRow(fixedUUID(), gid, fixedUUID(), 1000, int64(1000), 1.0, "Dinner", "food", "USD", "", fixedTime(), fixedTime(), fixedTime(), &creator)

	mock.ExpectQuery("SELECT .*created_by FROM expenses WHERE group_id = .*").
		WithArgs(gid, 50, 0).
		WillReturnRows(rows)

	expenses, err := repo.ListExpensesByGroup(context.Background(), gid, 50, 0)
	require.NoError(t, err)
	require.Len(t, expenses, 1)
	require.NotNil(t, expenses[0].CreatedBy)
	assert.Equal(t, creator, *expenses[0].CreatedBy)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_UpdateExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectExec("UPDATE expenses SET").
		WithArgs(fixedUUID(), int64(2000), int64(2000), 1.0, "Lunch", "food", "USD", "", fixedTime(), pgxmock.AnyArg(), id, time.Time{}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))
	mock.ExpectExec("INSERT INTO expense_edits").
		WithArgs(id, fixedUUID(), fixedUUID(), pgxmock.AnyArg(), []string{"amount"}, int64(1500), int64(2000), "USD", "USD").
		WillReturnResult(pgxmock.NewResult("INSERT", 1))
	mock.ExpectCommit()

	e := &models.Expense{ID: id, PayerID: fixedUUID(), Amount: 2000, BaseAmount: 2000, FxRate: 1, Description: "Lunch", Category: "food", Currency: "USD", Date: fixedTime()}
	edit := &models.ExpenseEdit{ExpenseID: id, GroupID: fixedUUID(), EditedBy: fixedUUID(), ExpenseChange: models.ExpenseChange{
		Changed: []string{"amount"}, AmountBefore: 1500, AmountAfter: 2000, Currency: "USD",
	}}
	err := repo.UpdateExpense(context.Background(), e, edit)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_UpdateExpense_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectExec("UPDATE expenses SET").
		WithArgs(fixedUUID(), int64(2000), int64(2000), 1.0, "Lunch", "food", "USD", "", fixedTime(), pgxmock.AnyArg(), id, time.Time{}).
		WillReturnError(&pgconn.PgError{Code: pgerrcode.DivisionByZero}) // no such row
	mock.ExpectRollback()
	mock.ExpectQuery("SELECT EXISTS").WithArgs(id).WillReturnRows(pgxmock.NewRows([]string{"exists"}).AddRow(false))

	e := &models.Expense{ID: id, PayerID: fixedUUID(), Amount: 2000, BaseAmount: 2000, FxRate: 1, Description: "Lunch", Category: "food", Currency: "USD", Date: fixedTime()}
	err := repo.UpdateExpense(context.Background(), e, nil)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()
	deleter := uuid.New()

	mock.ExpectBegin()
	// Before its splits, in the order an edit locks them.
	mock.ExpectExec("SELECT 1 FROM expenses WHERE id = .* FOR UPDATE").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("SELECT", 1))
	mock.ExpectQuery("SELECT attachment_id FROM expense_attachments").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"attachment_id"}))
	mock.ExpectExec("DELETE FROM splits WHERE expense_id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))
	// What it was and who deleted it stay for the household feed.
	mock.ExpectExec("INSERT INTO expense_deletions .* FROM expenses WHERE id = .*").
		WithArgs(id, deleter).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))
	mock.ExpectExec("DELETE FROM expenses WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))
	mock.ExpectCommit()

	_, err := repo.DeleteExpense(context.Background(), id, deleter)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteExpense_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()
	deleter := uuid.New()

	mock.ExpectBegin()
	// Before its splits, in the order an edit locks them.
	mock.ExpectExec("SELECT 1 FROM expenses WHERE id = .* FOR UPDATE").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("SELECT", 1))
	mock.ExpectQuery("SELECT attachment_id FROM expense_attachments").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"attachment_id"}))
	mock.ExpectExec("DELETE FROM splits WHERE expense_id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 0))
	mock.ExpectExec("INSERT INTO expense_deletions").
		WithArgs(id, deleter).
		WillReturnResult(pgxmock.NewResult("INSERT", 0))
	mock.ExpectExec("DELETE FROM expenses WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 0))
	mock.ExpectRollback()

	_, err := repo.DeleteExpense(context.Background(), id, deleter)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_CreateSplit(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)

	s := &models.Split{
		ExpenseID: fixedUUID(),
		UserID:    fixedUUID(),
		Amount:    500,
		IsSettled: false,
	}

	mock.ExpectExec("INSERT INTO splits").
		WithArgs(pgxmock.AnyArg(), s.ExpenseID, s.UserID, s.Amount, s.IsSettled, pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))

	err := repo.CreateSplit(context.Background(), s)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, s.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_ListSplitsByExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	eid := fixedUUID()

	cols := []string{"id", "expense_id", "user_id", "amount", "is_settled", "created_at"}
	rows := pgxmock.NewRows(cols).AddRow(fixedUUID(), eid, fixedUUID(), 500, false, fixedTime())

	mock.ExpectQuery("SELECT .* FROM splits WHERE expense_id = .*").
		WithArgs(eid).
		WillReturnRows(rows)

	splits, err := repo.ListSplitsByExpense(context.Background(), eid)
	require.NoError(t, err)
	assert.Len(t, splits, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_UpdateSplit(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectExec("UPDATE splits SET").
		WithArgs(fixedUUID(), int64(300), true, id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	s := &models.Split{ID: id, UserID: fixedUUID(), Amount: 300, IsSettled: true}
	err := repo.UpdateSplit(context.Background(), s)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_UpdateSplit_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectExec("UPDATE splits SET").
		WithArgs(fixedUUID(), int64(300), true, id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))

	s := &models.Split{ID: id, UserID: fixedUUID(), Amount: 300, IsSettled: true}
	err := repo.UpdateSplit(context.Background(), s)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteSplit(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM splits WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))

	err := repo.DeleteSplit(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteSplit_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM splits WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 0))

	err := repo.DeleteSplit(context.Background(), id)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_CreateSettlement(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)

	s := &models.Settlement{
		GroupID:    fixedUUID(),
		FromUserID: fixedUUID(),
		ToUserID:   fixedUUID(),
		Amount:     500,
		CreatedBy:  fixedUUID(),
	}

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectExec("SELECT id FROM settlements WHERE group_id = .* FOR UPDATE").
		WithArgs(s.GroupID).
		WillReturnResult(pgxmock.NewResult("SELECT", 0))
	mock.ExpectExec("INSERT INTO settlements").
		WithArgs(pgxmock.AnyArg(), s.GroupID, s.FromUserID, s.ToUserID, s.Amount, models.SettlementStatusPending, s.CreatedBy, pgxmock.AnyArg(), s.RespondedAt).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))
	mock.ExpectCommit()

	err := repo.CreateSettlement(context.Background(), s)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, s.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_ListSettlementsByGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	gid := fixedUUID()

	cols := []string{"id", "group_id", "from_user_id", "to_user_id", "amount", "status", "created_by", "responded_at", "created_at"}
	rows := pgxmock.NewRows(cols).AddRow(fixedUUID(), gid, fixedUUID(), fixedUUID(), 500, models.SettlementStatusPending, fixedUUID(), nil, fixedTime())

	mock.ExpectQuery("SELECT .* FROM settlements WHERE group_id = .*").
		WithArgs(gid, 50, 0).
		WillReturnRows(rows)

	settlements, err := repo.ListSettlementsByGroup(context.Background(), gid, 50, 0)
	require.NoError(t, err)
	assert.Len(t, settlements, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteSettlement(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectQuery("DELETE FROM settlements WHERE id = .*").
		WithArgs(id, models.SettlementStatusPending).
		WillReturnRows(pgxmock.NewRows([]string{"count"}).AddRow(1))

	err := repo.DeleteSettlement(context.Background(), id, models.SettlementStatusPending)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteSettlement_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectQuery("DELETE FROM settlements WHERE id = .*").
		WithArgs(id, models.SettlementStatusPending).
		WillReturnRows(pgxmock.NewRows([]string{"count"}).AddRow(0))

	err := repo.DeleteSettlement(context.Background(), id, models.SettlementStatusPending)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_CreateRecurringExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)

	re := &models.RecurringExpense{
		GroupID:     fixedUUID(),
		PayerID:     fixedUUID(),
		Amount:      1000,
		Description: "Rent",
		Category:    "housing",
		Frequency:   "monthly",
		NextDue:     fixedTime(),
		IsActive:    true,
	}

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectQuery("INSERT INTO recurring_expenses").
		WithArgs(pgxmock.AnyArg(), re.GroupID, re.PayerID, re.Amount, re.Description, re.Category, re.Currency, re.Frequency, re.NextDue, re.IsActive, pgxmock.AnyArg(), pgxmock.AnyArg(), pgxmock.AnyArg(), re.AnchorDay).
		WillReturnRows(pgxmock.NewRows([]string{"split_everyone"}).AddRow(false))
	mock.ExpectCommit()

	err := repo.CreateRecurringExpense(context.Background(), re)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, re.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetRecurringExpenseByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "payer_id", "amount", "description", "category", "currency", "frequency", "next_due", "is_active", "created_at", "split_mode", "split_inputs", "split_everyone", "anchor_day", "time_zone"}).
		AddRow(id, fixedUUID(), fixedUUID(), 1000, "Rent", "housing", "USD", "monthly", fixedTime(), true, fixedTime(), "payer_only", "[]", false, nil, "UTC")

	mock.ExpectQuery("SELECT .* FROM recurring_expenses WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	re, err := repo.GetRecurringExpenseByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, re.ID)
	assert.Equal(t, &models.RecurringSchedule{NextDue: fixedTime(), IsActive: true, TimeZone: "UTC"}, re.Read)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetRecurringExpenseByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM recurring_expenses WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	re, err := repo.GetRecurringExpenseByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, re)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_ListRecurringExpenses(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	gid := fixedUUID()

	cols := []string{"id", "group_id", "payer_id", "amount", "description", "category", "frequency", "next_due", "is_active", "created_at", "currency", "split_mode", "split_inputs", "split_everyone"}
	rows := pgxmock.NewRows(cols).AddRow(fixedUUID(), gid, fixedUUID(), 1000, "Rent", "housing", "monthly", fixedTime(), true, fixedTime(), "USD", "payer_only", "[]", true)

	mock.ExpectQuery("SELECT .* FROM recurring_expenses WHERE group_id = .*").
		WithArgs(gid, 50, 0).
		WillReturnRows(rows)

	expenses, err := repo.ListRecurringExpenses(context.Background(), gid, 50, 0)
	require.NoError(t, err)
	assert.Len(t, expenses, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_UpdateRecurringExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectQuery("SELECT next_due, anchor_day, is_active, household_time_zone\\(group_id\\)\\s+FROM recurring_expenses").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"next_due", "anchor_day", "is_active", "time_zone"}).AddRow(fixedTime(), nil, true, "UTC"))
	mock.ExpectQuery("UPDATE recurring_expenses").
		WithArgs(fixedUUID(), int64(2000), "New Rent", "housing", "USD", "monthly", fixedTime(), pgxmock.AnyArg(), true, pgxmock.AnyArg(), pgxmock.AnyArg(), id, fixedTime(), pgxmock.AnyArg(), true).
		WillReturnRows(pgxmock.NewRows([]string{"split_everyone"}).AddRow(false))
	mock.ExpectCommit()

	re := &models.RecurringExpense{ID: id, PayerID: fixedUUID(), Amount: 2000, Description: "New Rent", Category: "housing", Currency: "USD", Frequency: "monthly", NextDue: fixedTime(), IsActive: true}
	err := repo.UpdateRecurringExpense(context.Background(), re)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

// An edit saves what was decided from the schedule it was read with, and
// decides again under a lock when the job charged the rule meanwhile.
func TestFinanceRepo_UpdateRecurringExpense_ChargedMeanwhile(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id, read, moved := fixedUUID(), time.Now().Add(-time.Minute), time.Now().AddDate(0, 1, 0)
	args := func(from time.Time) []any {
		return []any{fixedUUID(), int64(2000), "New Rent", "housing", "USD", "monthly", from.UTC(), pgxmock.AnyArg(), true, pgxmock.AnyArg(), pgxmock.AnyArg(), id, from, pgxmock.AnyArg(), true}
	}

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectQuery("UPDATE recurring_expenses").WithArgs(args(read)...).WillReturnError(&pgconn.PgError{Code: pgerrcode.DivisionByZero})
	mock.ExpectRollback()
	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectQuery("SELECT next_due, .* FOR UPDATE").WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"next_due", "anchor_day", "is_active", "time_zone"}).AddRow(moved, nil, true, "UTC"))
	mock.ExpectQuery("UPDATE recurring_expenses").WithArgs(args(moved)...).WillReturnRows(pgxmock.NewRows([]string{"split_everyone"}).AddRow(false))
	mock.ExpectCommit()

	re := &models.RecurringExpense{ID: id, PayerID: fixedUUID(), Amount: 2000, Description: "New Rent", Category: "housing", Currency: "USD", Frequency: "monthly",
		NextDue: read, IsActive: true, Read: &models.RecurringSchedule{NextDue: read, IsActive: true, TimeZone: "UTC"}}
	require.NoError(t, repo.UpdateRecurringExpense(context.Background(), re))
	assert.True(t, moved.Equal(re.NextDue), "the charged period is not charged again")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_UpdateRecurringExpense_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	expectHousehold(mock)
	mock.ExpectQuery("SELECT next_due, anchor_day, is_active, household_time_zone\\(group_id\\)\\s+FROM recurring_expenses").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"next_due", "anchor_day", "is_active", "time_zone"}))
	mock.ExpectRollback()

	re := &models.RecurringExpense{ID: id, PayerID: fixedUUID(), Amount: 2000, Description: "New Rent", Category: "housing", Currency: "USD", Frequency: "monthly", NextDue: fixedTime(), IsActive: true}
	err := repo.UpdateRecurringExpense(context.Background(), re)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteRecurringExpense(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM recurring_expenses WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))

	err := repo.DeleteRecurringExpense(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_DeleteRecurringExpense_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM recurring_expenses WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 0))

	err := repo.DeleteRecurringExpense(context.Background(), id)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetSplitByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "expense_id", "user_id", "amount", "is_settled", "created_at"}).
		AddRow(id, fixedUUID(), fixedUUID(), 500, false, fixedTime())

	mock.ExpectQuery("SELECT .* FROM splits WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	s, err := repo.GetSplitByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, s.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetSplitByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM splits WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	s, err := repo.GetSplitByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, s)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetSettlementByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "from_user_id", "to_user_id", "amount", "status", "created_by", "responded_at", "created_at"}).
		AddRow(id, fixedUUID(), fixedUUID(), fixedUUID(), 500, models.SettlementStatusConfirmed, fixedUUID(), nil, fixedTime())

	mock.ExpectQuery("SELECT .* FROM settlements WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	s, err := repo.GetSettlementByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, s.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetSettlementByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM settlements WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	s, err := repo.GetSettlementByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, s)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_GetGroupBalanceAggregates(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)
	gid := fixedUUID()

	userA := uuid.MustParse("00000000-0000-0000-0000-000000000001")
	userB := uuid.MustParse("00000000-0000-0000-0000-000000000002")

	cols := []string{"user_id", "expense_paid", "split_owed", "settled_out", "settled_in"}
	rows := pgxmock.NewRows(cols).
		AddRow(userA, int64(10000), int64(5000), int64(0), int64(0)).
		AddRow(userB, int64(0), int64(5000), int64(0), int64(0))

	mock.ExpectQuery("split_owed AS").
		WithArgs(gid).
		WillReturnRows(rows)

	aggregates, err := repo.GetGroupBalanceAggregates(context.Background(), gid)
	require.NoError(t, err)
	require.Len(t, aggregates, 2)
	assert.Equal(t, userA, aggregates[0].UserID)
	assert.Equal(t, int64(10000), aggregates[0].ExpensePaid)
	assert.Equal(t, int64(5000), aggregates[0].SplitOwed)
	assert.Equal(t, userB, aggregates[1].UserID)
	assert.Equal(t, int64(0), aggregates[1].ExpensePaid)
	assert.Equal(t, int64(5000), aggregates[1].SplitOwed)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestFinanceRepo_CreateExpenseWithSplits(t *testing.T) {
	mock := newMockDB(t)
	repo := NewFinanceRepo(mock)

	e := &models.Expense{
		GroupID:     fixedUUID(),
		PayerID:     fixedUUID(),
		Amount:      1000,
		BaseAmount:  1000,
		FxRate:      1,
		Description: "Dinner",
		Category:    "food",
		Currency:    "USD",
		Date:        fixedTime(),
	}
	splits := []models.Split{
		{UserID: fixedUUID(), Amount: 500, IsSettled: false},
		{UserID: fixedUUID(), Amount: 500, IsSettled: false},
	}

	mock.ExpectBegin()
	mock.ExpectExec("INSERT INTO expenses").
		WithArgs(pgxmock.AnyArg(), e.GroupID, e.PayerID, e.Amount, e.BaseAmount, e.FxRate, e.Description, e.Category, e.Currency, e.Notes, e.Date, pgxmock.AnyArg(), pgxmock.AnyArg(), e.CreatedBy).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))
	mock.ExpectExec("INSERT INTO splits").
		WithArgs(pgxmock.AnyArg(), pgxmock.AnyArg(), []uuid.UUID{splits[0].UserID, splits[1].UserID}, []int64{500, 500}, []bool{false, false}, pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("INSERT", 2))
	mock.ExpectCommit()

	err := repo.CreateExpenseWithSplits(context.Background(), e, splits)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, e.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}
