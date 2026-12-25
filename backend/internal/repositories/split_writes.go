package repositories

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
)

// changeShares changes one share of an expense. Whoever asked read the expense
// and its shares before, and someone may have edited either since: the change
// is kept only when, with it, the shares still add up to the expense and name
// nobody twice (ErrExpenseChanged otherwise). An edit of the expense that read
// the shares as they were before is refused the same way, by updated_at.
func (r *FinanceRepo) changeShares(ctx context.Context, expenseID uuid.UUID, change func(tx pgx.Tx) error) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	// The household first, as everywhere: a merge takes it for itself.
	if _, err := tx.Exec(ctx, `SELECT 1 FROM groups WHERE id = (SELECT group_id FROM expenses WHERE id = $1) FOR SHARE`, expenseID); err != nil {
		return err
	}
	var total int64
	if err := tx.QueryRow(ctx, `
		UPDATE expenses SET updated_at = GREATEST(clock_timestamp(), updated_at + interval '1 microsecond')
		WHERE id = $1 RETURNING base_amount`, expenseID).Scan(&total); err != nil {
		return err
	}
	if err := change(tx); err != nil {
		return err
	}
	// Whose share is settled follows who paid, as of now: someone may have
	// named another payer since the expense was read.
	if _, err := tx.Exec(ctx, `
		UPDATE splits s SET is_settled = (s.user_id = e.payer_id) FROM expenses e
		WHERE e.id = $1 AND s.expense_id = e.id AND s.is_settled <> (s.user_id = e.payer_id)`, expenseID); err != nil {
		return err
	}
	var whole, merged bool
	if err := tx.QueryRow(ctx, `
		SELECT COALESCE(sum(s.amount), 0) = $2 AND count(*) = count(DISTINCT s.user_id),
			COALESCE(bool_or(m.merged_into IS NOT NULL AND m.left_at IS NOT NULL), FALSE)
		FROM splits s
		JOIN expenses e ON e.id = s.expense_id
		LEFT JOIN group_memberships m ON m.group_id = e.group_id AND m.user_id = s.user_id
		WHERE s.expense_id = $1`, expenseID, total).Scan(&whole, &merged); err != nil {
		return err
	}
	if merged {
		return ErrMemberMerged
	}
	if !whole {
		return ErrExpenseChanged
	}
	return tx.Commit(ctx)
}

// CreateSplit adds a share to an expense.
func (r *FinanceRepo) CreateSplit(ctx context.Context, s *models.Split) error {
	if s.ID == uuid.Nil {
		s.ID = uuid.New()
	}
	s.CreatedAt = time.Now().UTC()
	return r.changeShares(ctx, s.ExpenseID, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `
			INSERT INTO splits (id, expense_id, user_id, amount, is_settled, created_at, group_id)
			VALUES ($1, $2, $3, $4, $5, $6, (SELECT group_id FROM expenses WHERE id = $2))
		`, s.ID, s.ExpenseID, s.UserID, s.Amount, s.IsSettled, s.CreatedAt)
		return err
	})
}

// UpdateSplit changes a share of s.ExpenseID.
func (r *FinanceRepo) UpdateSplit(ctx context.Context, s *models.Split) error {
	return r.changeShares(ctx, s.ExpenseID, func(tx pgx.Tx) error {
		cmd, err := tx.Exec(ctx, `UPDATE splits SET user_id = $1, amount = $2, is_settled = $3 WHERE id = $4 AND expense_id = $5`,
			s.UserID, s.Amount, s.IsSettled, s.ID, s.ExpenseID)
		return oneSplit(cmd.RowsAffected(), err)
	})
}

// DeleteSplit takes a share out of an expense.
func (r *FinanceRepo) DeleteSplit(ctx context.Context, expenseID, id uuid.UUID) error {
	return r.changeShares(ctx, expenseID, func(tx pgx.Tx) error {
		cmd, err := tx.Exec(ctx, `DELETE FROM splits WHERE id = $1 AND expense_id = $2`, id, expenseID)
		return oneSplit(cmd.RowsAffected(), err)
	})
}

func oneSplit(rows int64, err error) error {
	if err == nil && rows == 0 {
		return fmt.Errorf("split not found: %w", pgx.ErrNoRows)
	}
	return err
}
