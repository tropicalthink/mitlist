package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// One person gives their share away while another corrects the amount. Each
// read the expense before the other saved: saved over each other, the shares
// no longer added up and the household's balances were off by the rest.
func TestAShareAndItsExpenseChangedAtOnce_StillAddUp(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	repo := repositories.NewFinanceRepo(testDB)
	money := services.NewFinanceService(repo, newTestGroupRepo())
	expense := &models.Expense{GroupID: w.group.ID, PayerID: w.alice.ID, Amount: 300, Description: "Bread", Category: "groceries", Currency: "EUR"}
	half := []services.ExpenseSplitInput{{UserID: w.alice.ID}, {UserID: w.bob.ID}}
	require.NoError(t, money.CreateExpenseWithSplitMode(ctx, w.alice.ID, expense, "equal", half))
	read := func() (*services.OpenExpense, []models.Split) {
		e, err := money.OpenExpense(ctx, w.alice.ID, expense.ID)
		require.NoError(t, err)
		splits, err := repo.ListSplitsByExpense(ctx, expense.ID)
		require.NoError(t, err)
		return e, splits
	}
	addUp := func() {
		t.Helper()
		e, splits := read()
		var sum int64
		for _, s := range splits {
			sum += s.Amount
		}
		assert.Equal(t, e.BaseAmount, sum)
	}

	// The share was read, then the amount changed.
	_, splits := read()
	e, _ := read()
	e.Amount = 1000
	require.NoError(t, money.UpdateExpense(ctx, w.alice.ID, e, "", nil))
	stale := splits[1]
	stale.UserID = w.carol.ID
	require.Error(t, repo.UpdateSplit(ctx, &stale))
	addUp()

	// The expense was read, then the share changed hands: the edit must not
	// bring the old one back.
	e, splits = read()
	given := splits[0]
	for _, s := range splits {
		if s.UserID == w.bob.ID {
			given = s
		}
	}
	_, err := money.UpdateSplit(ctx, w.bob.ID, expense.ID, given.ID, func(s *models.Split) { s.UserID = w.carol.ID })
	require.NoError(t, err)
	e.Amount = 500
	require.ErrorIs(t, money.UpdateExpense(ctx, w.alice.ID, e, "", nil), repositories.ErrExpenseChanged)
	_, splits = read()
	var who []uuid.UUID
	for _, s := range splits {
		who = append(who, s.UserID)
	}
	assert.ElementsMatch(t, []uuid.UUID{w.alice.ID, w.carol.ID}, who)
	addUp()
}

// Someone takes a share while another corrects who paid: the payer of now owes
// nothing for their own share, and nobody else is let off theirs.
func TestAShareAndWhoPaidChangedAtOnce_SettlesThePayersOwn(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	repo := repositories.NewFinanceRepo(testDB)
	money := services.NewFinanceService(repo, newTestGroupRepo())
	expense := &models.Expense{GroupID: w.group.ID, PayerID: w.alice.ID, Amount: 300, Description: "Bread", Category: "groceries", Currency: "EUR"}
	require.NoError(t, money.CreateExpenseWithSplitMode(ctx, w.alice.ID, expense, "equal",
		[]services.ExpenseSplitInput{{UserID: w.alice.ID}, {UserID: w.bob.ID}}))
	splits, err := repo.ListSplitsByExpense(ctx, expense.ID)
	require.NoError(t, err)
	e, err := money.OpenExpense(ctx, w.alice.ID, expense.ID)
	require.NoError(t, err)
	e.PayerID = w.carol.ID
	require.NoError(t, money.UpdateExpense(ctx, w.alice.ID, e, "", nil))

	// Carol takes Bob's share, read while Alice had paid.
	for _, s := range splits {
		if s.UserID == w.bob.ID {
			s.UserID, s.IsSettled = w.carol.ID, false
			require.NoError(t, repo.UpdateSplit(ctx, &s))
		}
	}
	splits, err = repo.ListSplitsByExpense(ctx, expense.ID)
	require.NoError(t, err)
	for _, s := range splits {
		assert.Equal(t, s.UserID == w.carol.ID, s.IsSettled)
	}
}
