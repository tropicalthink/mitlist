package handlers

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// returnsWithin runs fn and reports whether it ended within d; it keeps
// running otherwise, and done closes when it does.
func returnsWithin(d time.Duration, fn func()) (ended bool, done chan struct{}) {
	done = make(chan struct{})
	go func() {
		defer close(done)
		fn()
	}()
	select {
	case <-done:
		return true, done
	case <-time.After(d):
		return false, done
	}
}

// A household's first expense is being saved (its transaction is open) when
// an admin changes the currency. The change must wait for it and then be
// refused: once it commits, the household has money in the old currency.
func TestACurrencyChangeWaitsForAFirstExpenseBeingSaved(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	groupRepo := newTestGroupRepo()
	groups := services.NewGroupService(groupRepo, newTestUserRepo())
	owner := createTestUser(t, "currency-wait@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Currency wait")
	_, err := testDB.Exec(ctx, `UPDATE groups SET currency = 'USD' WHERE id = $1`, house.ID)
	require.NoError(t, err)

	// The expense's transaction as the insert runs it: the household row
	// held shared, the expense written, not committed yet.
	tx, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer tx.Rollback(ctx)
	var currency string
	require.NoError(t, tx.QueryRow(ctx, `SELECT currency FROM groups WHERE id = $1 FOR SHARE`, house.ID).Scan(&currency))
	_, err = tx.Exec(ctx, `
		INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at)
		VALUES ($1, $2, $3, 1000, 1000, 1, 'Groceries', '', $4, '', NOW(), NOW(), NOW())`,
		uuid.New(), house.ID, owner.ID, currency)
	require.NoError(t, err)

	target := "JPY"
	if currency == target {
		target = "EUR"
	}
	var changeErr error
	ended, done := returnsWithin(300*time.Millisecond, func() {
		_, changeErr = groups.UpdateGroup(ctx, owner.ID, house.ID, services.UpdateGroupInput{Currency: &target})
	})
	require.False(t, ended, "the change decided before the expense being saved was in: %v", changeErr)
	require.NoError(t, tx.Commit(ctx))
	<-done

	var invalid *api.ValidationError
	require.True(t, errors.As(changeErr, &invalid), "the change must be refused once the expense is in, got %v", changeErr)
	stored, err := groupRepo.GetGroupByID(ctx, house.ID)
	require.NoError(t, err)
	require.Equal(t, currency, stored.Currency)
}

// The other order: the currency change holds the household (it has checked
// there is no money yet) when an expense worked out in the old currency is
// saved. The expense waits, sees the new currency and is refused rather than
// stored at rate 1 in a household that no longer counts in it.
func TestAnExpenseInTheOldCurrencyIsRefusedAfterAChange(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	owner := createTestUser(t, "currency-refuse@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Currency refuse")
	_, err := testDB.Exec(ctx, `UPDATE groups SET currency = 'USD' WHERE id = $1`, house.ID)
	require.NoError(t, err)
	stored, err := newTestGroupRepo().GetGroupByID(ctx, house.ID)
	require.NoError(t, err)
	old := stored.Currency

	tx, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer tx.Rollback(ctx)
	_, err = tx.Exec(ctx, `SELECT id FROM groups WHERE id = $1 FOR UPDATE`, house.ID)
	require.NoError(t, err)

	expense := &models.Expense{
		GroupID: house.ID, PayerID: owner.ID, Amount: 1000, BaseAmount: 1000, FxRate: 1,
		Currency: old, BaseCurrency: old, Description: "Groceries", Date: time.Now(),
	}
	var saveErr error
	ended, done := returnsWithin(300*time.Millisecond, func() {
		saveErr = newTestFinanceRepo().CreateExpenseWithSplits(ctx, expense, []models.Split{{UserID: owner.ID, Amount: 1000}})
	})
	require.False(t, ended, "the expense was saved past a currency change in progress: %v", saveErr)
	_, err = tx.Exec(ctx, `UPDATE groups SET currency = 'JPY' WHERE id = $1`, house.ID)
	require.NoError(t, err)
	require.NoError(t, tx.Commit(ctx))
	<-done

	require.ErrorIs(t, saveErr, repositories.ErrHouseholdCurrencyChanged)
	expenses, err := newTestFinanceRepo().ListExpensesByGroup(ctx, house.ID, 10, 0)
	require.NoError(t, err)
	require.Empty(t, expenses)
}
