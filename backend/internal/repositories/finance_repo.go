package repositories

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/recurringschedule"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// FinanceRepo handles raw SQL operations for financial domain entities.
type FinanceRepo struct {
	pool DBTX
}

// NewFinanceRepo creates a new FinanceRepo.
func NewFinanceRepo(pool DBTX) *FinanceRepo {
	return &FinanceRepo{pool: pool}
}

// ------------------------------------------------------------------
// Expenses
// ------------------------------------------------------------------

// ErrHouseholdCurrencyChanged reports an expense worked out in a household
// currency the household no longer counts in.
var ErrHouseholdCurrencyChanged = errors.New("household currency changed")

// ErrExpenseChanged: an expense update was made from a version someone else
// has changed since; writing it would undo their change.
var ErrExpenseChanged = errors.New("expense changed since it was read")

// ErrMemberMerged: money was about to be put on a guest who turned out to be
// another member ("That was me", D-83). Everything of theirs moved to that
// member, so nobody could ever settle it.
var ErrMemberMerged = errors.New("this guest is another member now")

// holdHousehold keeps groupID's row, shared, until its transaction ends. A
// merge and a currency change take the row for themselves first, so what is
// written after it lands wholly before or after them: after a merge, money on
// the guest it ended is refused with ErrMemberMerged, and after a currency
// change, money counted in currency (when not empty) with
// ErrHouseholdCurrencyChanged.
func holdHousehold(groupID uuid.UUID, currency string, people ...uuid.UUID) []trip.Statement {
	var held int
	return []trip.Statement{
		{
			SQL:  `SELECT 1 / (CASE WHEN $2 = '' OR currency = $2 THEN 1 ELSE 0 END) FROM groups WHERE id = $1 FOR SHARE`,
			Args: []any{groupID, currency},
			Else: ErrHouseholdCurrencyChanged,
			Scan: func(row pgx.Row) error { return row.Scan(&held) },
		},
		// Its own statement: one that waited for the row still sees the
		// memberships as they were before the wait.
		trip.Check(ErrMemberMerged, `NOT EXISTS (SELECT 1 FROM group_memberships
			WHERE group_id = $1 AND user_id = ANY($2) AND left_at IS NOT NULL AND merged_into IS NOT NULL)`, groupID, people),
	}
}

// expensePeople are the people e's money is on.
func expensePeople(e *models.Expense, splits []models.Split) []uuid.UUID {
	people := []uuid.UUID{e.PayerID}
	for _, s := range splits {
		people = append(people, s.UserID)
	}
	return people
}

// CreateExpense inserts a new expense.
// MarkListItemsCharged marks the priced list items of itemIDs in groupID
// that no expense covers yet as charged in expenseID, and their lists as
// last charged by it, as "Generate expense" does (plans/072 thread 2: the
// shopping trip's "Add expense"). A later generate then charges only what
// was added since. Answers the lists whose items it marked.
func (r *FinanceRepo) MarkListItemsCharged(ctx context.Context, groupID, expenseID uuid.UUID, itemIDs []uuid.UUID) ([]uuid.UUID, error) {
	if len(itemIDs) == 0 {
		return nil, nil
	}
	rows, err := r.pool.Query(ctx, `
		WITH charged AS (
			UPDATE list_items li SET generated_expense_id = $2
			FROM lists l
			WHERE li.id = ANY($3) AND l.id = li.list_id AND l.group_id = $1
			  AND li.deleted_at IS NULL AND li.price_cents IS NOT NULL
			  AND li.generated_expense_id IS NULL
			RETURNING li.list_id
		), lists_charged AS (
			UPDATE lists SET generated_expense_id = $2
			WHERE id IN (SELECT DISTINCT list_id FROM charged)
		)
		SELECT DISTINCT list_id FROM charged
	`, groupID, expenseID, itemIDs)
	if err != nil {
		return nil, fmt.Errorf("mark list items charged: %w", err)
	}
	lists, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, fmt.Errorf("mark list items charged: %w", err)
	}
	return lists, nil
}

// ListsChargedIn answers the lists with an item that expenseID covers.
func (r *FinanceRepo) ListsChargedIn(ctx context.Context, expenseID uuid.UUID) ([]uuid.UUID, error) {
	rows, err := r.pool.Query(ctx, listsChargedIn, expenseID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func (r *FinanceRepo) CreateExpense(ctx context.Context, e *models.Expense) error {
	if e.ID == uuid.Nil {
		e.ID = uuid.New()
	}
	now := time.Now().UTC()
	e.CreatedAt = now
	e.UpdatedAt = now

	_, err := r.pool.Exec(ctx, `
		INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
	`, e.ID, e.GroupID, e.PayerID, e.Amount, e.BaseAmount, e.FxRate, e.Description, e.Category, e.Currency, e.Notes, e.Date, e.CreatedAt, e.UpdatedAt)
	return err
}

// GetExpenseByID retrieves an expense by its ID.
func (r *FinanceRepo) GetExpenseByID(ctx context.Context, id uuid.UUID) (*models.Expense, error) {
	row := r.pool.QueryRow(ctx, `
		SELECT id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at, created_by
		FROM expenses
		WHERE id = $1
	`, id)

	var e models.Expense
	err := row.Scan(&e.ID, &e.GroupID, &e.PayerID, &e.Amount, &e.BaseAmount, &e.FxRate, &e.Description, &e.Category, &e.Currency, &e.Notes, &e.Date, &e.CreatedAt, &e.UpdatedAt, &e.CreatedBy)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, fmt.Errorf("expense not found: %w", pgx.ErrNoRows)
		}
		return nil, err
	}
	return &e, nil
}

// ExpenseHousehold reads the household an expense is in, and who lives there,
// without being told which one it is, so that it is asked for together with
// the expense. Nobody has checked yet who may see it.
func (r *FinanceRepo) ExpenseHousehold(ctx context.Context, expenseID uuid.UUID) (*models.Group, []models.GroupMembership, error) {
	return r.householdOf(ctx, "expenses", expenseID)
}

// RecurringExpenseHousehold is ExpenseHousehold for a repeating expense.
func (r *FinanceRepo) RecurringExpenseHousehold(ctx context.Context, id uuid.UUID) (*models.Group, []models.GroupMembership, error) {
	return r.householdOf(ctx, "recurring_expenses", id)
}

func (r *FinanceRepo) householdOf(ctx context.Context, table string, id uuid.UUID) (*models.Group, []models.GroupMembership, error) {
	its := `(SELECT group_id FROM ` + table + ` WHERE id = $1)`
	var group models.Group
	var members []models.GroupMembership
	err := atOnce(ctx, r.pool,
		func(ctx context.Context) error {
			return scanGroup(r.pool.QueryRow(ctx, groupRow+` WHERE id = `+its, id), &group)
		},
		func(ctx context.Context) (err error) {
			members, err = listMemberships(ctx, r.pool, its, id)
			return err
		})
	if err != nil {
		return nil, nil, err
	}
	return &group, members, nil
}

// ListExpensesByGroup returns paginated expenses for a group.
func (r *FinanceRepo) ListExpensesByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Expense, error) {
	limit = clampLimit(limit)

	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at, created_by
		FROM expenses
		WHERE group_id = $1
		ORDER BY date DESC, created_at DESC, id DESC
		LIMIT $2 OFFSET $3
	`, groupID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Expense])
}

// ListSplitsOfPage returns the splits of the expenses ListExpensesByGroup
// answers for the same page.
func (r *FinanceRepo) ListSplitsOfPage(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Split, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT id, expense_id, user_id, amount, is_settled, created_at
		FROM splits
		WHERE expense_id = ANY(ARRAY(
			SELECT id FROM expenses
			WHERE group_id = $1
			ORDER BY date DESC, created_at DESC, id DESC
			LIMIT $2 OFFSET $3))
		ORDER BY created_at ASC
	`, groupID, clampLimit(limit), offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Split])
}

// ListExpensesInvolving returns, paginated like ListExpensesByGroup, the
// group's expenses userID paid or shares: what a former member still reads
// (D-82).
func (r *FinanceRepo) ListExpensesInvolving(ctx context.Context, groupID, userID uuid.UUID, limit, offset int) ([]models.Expense, error) {
	limit = clampLimit(limit)

	rows, err := r.pool.Query(ctx, `
		SELECT e.id, e.group_id, e.payer_id, e.amount, e.base_amount, e.fx_rate, e.description, e.category, e.currency, e.notes, e.date, e.created_at, e.updated_at, e.created_by
		FROM expenses e
		WHERE e.group_id = $1
		  AND (e.payer_id = $2 OR EXISTS (SELECT 1 FROM splits s WHERE s.expense_id = e.id AND s.user_id = $2))
		ORDER BY e.date DESC, e.created_at DESC, e.id DESC
		LIMIT $3 OFFSET $4
	`, groupID, userID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Expense])
}

// ListAllExpensesByGroup returns every expense for group-level financial projections.
func (r *FinanceRepo) ListAllExpensesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.Expense, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at, created_by
		FROM expenses
		WHERE group_id = $1
		ORDER BY date DESC, created_at DESC
	`, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Expense])
}

func (r *FinanceRepo) ListExpensesByDateRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.Expense, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at, created_by
		FROM expenses
		WHERE group_id = $1
		  AND date >= $2
		  AND date < $3
		ORDER BY date ASC
	`, groupID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Expense])
}

// UpdateExpense updates an existing expense and, when edit is not nil,
// records the edit for the household feed in the same transaction. e's
// UpdatedAt names the version the edit was made from: ErrExpenseChanged when
// someone else has written the expense since.
func (r *FinanceRepo) UpdateExpense(ctx context.Context, e *models.Expense, edit *models.ExpenseEdit) error {
	read := e.UpdatedAt
	e.UpdatedAt = time.Now().UTC()
	return r.saveEdit(ctx, e, slices.Concat(
		holdHousehold(e.GroupID, "", e.PayerID), updateExpenseRow(e, read), insertExpenseEdit(edit, e.UpdatedAt)))
}

// saveEdit runs the statements of an edit of e, all or none.
func (r *FinanceRepo) saveEdit(ctx context.Context, e *models.Expense, edit []trip.Statement) error {
	err := trip.Save(ctx, r.pool, edit...)
	if !errors.Is(err, ErrExpenseChanged) {
		return err
	}
	var exists bool
	if err := r.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM expenses WHERE id = $1)`, e.ID).Scan(&exists); err != nil {
		return err
	}
	if exists {
		return ErrExpenseChanged
	}
	return fmt.Errorf("expense not found: %w", pgx.ErrNoRows)
}

// updateExpenseRow writes e over the version read: e.UpdatedAt as it was
// read, before the edit. ErrExpenseChanged when someone else wrote it since.
func updateExpenseRow(e *models.Expense, read time.Time) []trip.Statement {
	return []trip.Statement{trip.Some(ErrExpenseChanged, `
		UPDATE expenses
		SET payer_id = $1, amount = $2, base_amount = $3, fx_rate = $4, description = $5, category = $6, currency = $7, notes = $8, date = $9, updated_at = $10
		WHERE id = $11 AND updated_at = $12
	`, e.PayerID, e.Amount, e.BaseAmount, e.FxRate, e.Description, e.Category, e.Currency, e.Notes, e.Date, e.UpdatedAt, e.ID, read)}
}

func insertExpenseEdit(edit *models.ExpenseEdit, at time.Time) []trip.Statement {
	if edit == nil {
		return nil
	}
	currencyBefore := edit.CurrencyBefore
	if currencyBefore == "" {
		currencyBefore = edit.Currency
	}
	return []trip.Statement{{SQL: `
		INSERT INTO expense_edits (expense_id, group_id, edited_by, edited_at, changed,
			amount_before, amount_after, currency_before, currency_after)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
	`, Args: []any{edit.ExpenseID, edit.GroupID, edit.EditedBy, at, edit.Changed,
		edit.AmountBefore, edit.AmountAfter, currencyBefore, edit.Currency}}}
}

// UpdateExpenseWithSplits updates an expense and replaces all of its splits
// in a single transaction, keeping base_amount and the split sum consistent,
// and records edit (when not nil) for the household feed. ErrExpenseChanged
// as for UpdateExpense.
func (r *FinanceRepo) UpdateExpenseWithSplits(ctx context.Context, e *models.Expense, splits []models.Split, edit *models.ExpenseEdit) error {
	read := e.UpdatedAt
	e.UpdatedAt = time.Now().UTC()
	for i := range splits {
		s := &splits[i]
		if s.ID == uuid.Nil {
			s.ID = uuid.New()
		}
		s.ExpenseID = e.ID
		if s.CreatedAt.IsZero() {
			s.CreatedAt = e.UpdatedAt
		}
	}
	return r.saveEdit(ctx, e, slices.Concat(
		holdHousehold(e.GroupID, "", expensePeople(e, splits)...),
		updateExpenseRow(e, read),
		[]trip.Statement{{SQL: `DELETE FROM splits WHERE expense_id = $1`, Args: []any{e.ID}}},
		insertingSplits(splits),
		insertExpenseEdit(edit, e.UpdatedAt)))
}

// DeleteExpense removes an expense and its dependent splits, keeping what it
// was and who deleted it for the household feed (expense_deletions). It
// returns the expense's receipt attachments that nothing else links to,
// which the caller deletes with their files: the cascade only removes the
// links.
func (r *FinanceRepo) DeleteExpense(ctx context.Context, id, deletedBy uuid.UUID) ([]uuid.UUID, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	// The expense first, then its splits, as an edit does: the other way
	// round, an edit and a delete at the same moment waited for each other.
	if err := trip.Later(ctx, tx, `SELECT 1 FROM expenses WHERE id = $1 FOR UPDATE`, id); err != nil {
		return nil, err
	}

	rows, err := tx.Query(ctx, `SELECT attachment_id FROM expense_attachments WHERE expense_id = $1`, id)
	if err != nil {
		return nil, err
	}
	linked, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, err
	}

	err = trip.Later(ctx, tx, deleteSplits, id)
	if err != nil {
		return nil, err
	}

	err = trip.Later(ctx, tx, noteExpenseDeleted, id, deletedBy)
	if err != nil {
		return nil, err
	}

	cmd, err := tx.Exec(ctx, deleteExpense, id)
	if err != nil {
		return nil, err
	}
	if cmd.RowsAffected() == 0 {
		return nil, fmt.Errorf("expense not found: %w", pgx.ErrNoRows)
	}
	receipts, err := unlinkedAttachments(ctx, tx, linked)
	if err != nil {
		return nil, err
	}
	return receipts, tx.Commit(ctx)
}

// ------------------------------------------------------------------
// Splits
// ------------------------------------------------------------------

// CreateSplit inserts a new split.
func (r *FinanceRepo) CreateSplit(ctx context.Context, s *models.Split) error {
	if s.ID == uuid.Nil {
		s.ID = uuid.New()
	}
	s.CreatedAt = time.Now().UTC()

	_, err := r.pool.Exec(ctx, `
		INSERT INTO splits (id, expense_id, user_id, amount, is_settled, created_at, group_id)
		VALUES ($1, $2, $3, $4, $5, $6, (SELECT group_id FROM expenses WHERE id = $2))
	`, s.ID, s.ExpenseID, s.UserID, s.Amount, s.IsSettled, s.CreatedAt)
	return err
}

// InsertSplits writes splits, each with its expense's household, in one
// statement: an expense shared by a whole hall is one insert, not one per
// person.
func InsertSplits(ctx context.Context, db DBTX, splits []models.Split) error {
	if len(splits) == 0 {
		return nil
	}
	_, err := db.Exec(ctx, insertSplits, splitColumns(splits)...)
	return err
}

// insertSplitsLater is InsertSplits, told of a failure by the commit.
func insertingSplits(splits []models.Split) []trip.Statement {
	if len(splits) == 0 {
		return nil
	}
	return []trip.Statement{{SQL: insertSplits, Args: splitColumns(splits)}}
}

const insertSplits = `
		INSERT INTO splits (id, expense_id, user_id, amount, is_settled, created_at, group_id)
		SELECT s.id, s.expense_id, s.user_id, s.amount, s.is_settled, s.created_at,
		       (SELECT group_id FROM expenses WHERE id = s.expense_id)
		FROM unnest($1::uuid[], $2::uuid[], $3::uuid[], $4::bigint[], $5::boolean[], $6::timestamptz[])
		     AS s(id, expense_id, user_id, amount, is_settled, created_at)
	`

func splitColumns(splits []models.Split) []any {
	ids := make([]uuid.UUID, len(splits))
	expenseIDs := make([]uuid.UUID, len(splits))
	userIDs := make([]uuid.UUID, len(splits))
	amounts := make([]int64, len(splits))
	settled := make([]bool, len(splits))
	created := make([]time.Time, len(splits))
	for i, s := range splits {
		ids[i], expenseIDs[i], userIDs[i] = s.ID, s.ExpenseID, s.UserID
		amounts[i], settled[i], created[i] = s.Amount, s.IsSettled, s.CreatedAt
	}
	return []any{ids, expenseIDs, userIDs, amounts, settled, created}
}

// ListSplitsByExpense returns all splits for an expense.
func (r *FinanceRepo) ListSplitsByExpense(ctx context.Context, expenseID uuid.UUID) ([]models.Split, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT id, expense_id, user_id, amount, is_settled, created_at
		FROM splits
		WHERE expense_id = $1
		ORDER BY created_at ASC
	`, expenseID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Split])
}

// ListSplitsByExpenseIDs returns the splits of the given expenses.
func (r *FinanceRepo) ListSplitsByExpenseIDs(ctx context.Context, expenseIDs []uuid.UUID) ([]models.Split, error) {
	if len(expenseIDs) == 0 {
		return nil, nil
	}
	rows, err := r.pool.Query(ctx, `
		SELECT id, expense_id, user_id, amount, is_settled, created_at
		FROM splits
		WHERE expense_id = ANY($1)
		ORDER BY created_at ASC
	`, expenseIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Split])
}

// UpdateSplit updates an existing split.
func (r *FinanceRepo) UpdateSplit(ctx context.Context, s *models.Split) error {
	cmd, err := r.pool.Exec(ctx, `
		UPDATE splits
		SET user_id = $1, amount = $2, is_settled = $3
		WHERE id = $4
	`, s.UserID, s.Amount, s.IsSettled, s.ID)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return fmt.Errorf("split not found: %w", pgx.ErrNoRows)
	}
	return nil
}

// DeleteSplit removes a split by ID.
func (r *FinanceRepo) DeleteSplit(ctx context.Context, id uuid.UUID) error {
	cmd, err := r.pool.Exec(ctx, `DELETE FROM splits WHERE id = $1`, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return fmt.Errorf("split not found: %w", pgx.ErrNoRows)
	}
	return nil
}

// ------------------------------------------------------------------
// Settlements
// ------------------------------------------------------------------

// CreateSettlement inserts a new settlement using SELECT FOR UPDATE to prevent races.
func (r *FinanceRepo) CreateSettlement(ctx context.Context, s *models.Settlement) error {
	if s.ID == uuid.Nil {
		s.ID = uuid.New()
	}
	s.CreatedAt = time.Now().UTC()

	if s.Status == "" {
		s.Status = models.SettlementStatusPending
	}
	return trip.Save(ctx, r.pool, append(holdHousehold(s.GroupID, "", s.FromUserID, s.ToUserID),
		// Lock existing settlements in this group to prevent race conditions.
		trip.Statement{SQL: `SELECT id FROM settlements WHERE group_id = $1 FOR UPDATE`, Args: []any{s.GroupID}},
		trip.Statement{SQL: `
			INSERT INTO settlements (id, group_id, from_user_id, to_user_id, amount, status, created_by, created_at, responded_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
		`, Args: []any{s.ID, s.GroupID, s.FromUserID, s.ToUserID, s.Amount, s.Status, s.CreatedBy, s.CreatedAt, s.RespondedAt}})...)
}

// ListSettlementsByGroup returns paginated settlements for a group.
func (r *FinanceRepo) ListSettlementsByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Settlement, error) {
	limit = clampLimit(limit)

	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, from_user_id, to_user_id, amount, status, created_by, responded_at, created_at
		FROM settlements
		WHERE group_id = $1
		ORDER BY created_at DESC, id DESC
		LIMIT $2 OFFSET $3
	`, groupID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Settlement])
}

// ListSettlementsInvolving returns, paginated like ListSettlementsByGroup,
// the group's settlements userID paid or received: what a former member still
// reads (D-82).
func (r *FinanceRepo) ListSettlementsInvolving(ctx context.Context, groupID, userID uuid.UUID, limit, offset int) ([]models.Settlement, error) {
	limit = clampLimit(limit)

	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, from_user_id, to_user_id, amount, status, created_by, responded_at, created_at
		FROM settlements
		WHERE group_id = $1 AND (from_user_id = $2 OR to_user_id = $2)
		ORDER BY created_at DESC, id DESC
		LIMIT $3 OFFSET $4
	`, groupID, userID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	return pgx.CollectRows(rows, pgx.RowToStructByName[models.Settlement])
}

// settlementRequestRead marks "confirm this payment" read for whoever it
// asked once the payment in the statement's answered rows is answered or gone:
// the inbox kept it under "Needs you" with nothing left to do.
const settlementRequestRead = `request_read AS (
			UPDATE notifications n
			SET is_read = true, read_at = now()
			FROM answered a, group_memberships m
			WHERE m.group_id = a.group_id
			  AND n.user_id = m.user_id
			  AND n.is_read = false
			  AND n.type = 'settlement_requested'
			  AND n.data->>'id' = a.id::text
		)`

// UpdateSettlementStatus transitions a pending settlement to confirmed or
// declined. Returns pgx.ErrNoRows (wrapped) if the settlement does not exist
// or is no longer pending, making concurrent responses idempotent-safe.
func (r *FinanceRepo) UpdateSettlementStatus(ctx context.Context, id uuid.UUID, status models.SettlementStatus, respondedAt time.Time) error {
	var answered int
	err := r.pool.QueryRow(ctx, `
		WITH answered AS (
			UPDATE settlements
			SET status = $2, responded_at = $3
			WHERE id = $1 AND status = 'pending'
			RETURNING id, group_id
		), `+settlementRequestRead+`
		SELECT count(*) FROM answered
	`, id, status, respondedAt).Scan(&answered)
	if err != nil {
		return err
	}
	if answered == 0 {
		return fmt.Errorf("pending settlement not found: %w", pgx.ErrNoRows)
	}
	return nil
}

// DeleteSettlement removes a settlement while it still has the status the
// caller authorized the delete against. Returns pgx.ErrNoRows (wrapped) if it
// is gone or its status has moved on, so a cancel never removes a settlement
// confirmed after the canceller read it.
func (r *FinanceRepo) DeleteSettlement(ctx context.Context, id uuid.UUID, status models.SettlementStatus) error {
	var gone int
	err := r.pool.QueryRow(ctx, `
		WITH answered AS (
			DELETE FROM settlements WHERE id = $1 AND status = $2 RETURNING id, group_id
		), `+settlementRequestRead+`
		SELECT count(*) FROM answered
	`, id, status).Scan(&gone)
	if err != nil {
		return err
	}
	if gone == 0 {
		return fmt.Errorf("settlement not found in status %s: %w", status, pgx.ErrNoRows)
	}
	return nil
}

// ------------------------------------------------------------------
// Recurring Expenses
// ------------------------------------------------------------------

// CreateRecurringExpense inserts a new recurring expense.
func (r *FinanceRepo) CreateRecurringExpense(ctx context.Context, re *models.RecurringExpense) error {
	if re.ID == uuid.Nil {
		re.ID = uuid.New()
	}
	re.CreatedAt = time.Now().UTC()

	if re.SplitMode == "" {
		re.SplitMode = "payer_only"
	}
	if re.SplitInputs == nil {
		re.SplitInputs = []models.RecurringSplitInput{}
	}
	splitInputsJSON, err := json.Marshal(re.SplitInputs)
	if err != nil {
		return fmt.Errorf("marshal split_inputs: %w", err)
	}

	return trip.Save(ctx, r.pool, append(holdHousehold(re.GroupID, "", recurringPeople(re)...), trip.Statement{SQL: `
		INSERT INTO recurring_expenses (id, group_id, payer_id, amount, description, category, currency, frequency, next_due, is_active, created_at, split_mode, split_inputs, anchor_day, split_everyone)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13::jsonb, $14, ` + splitsEveryoneLivingSQL("$2", "$12", "$13") + `)
		RETURNING split_everyone
	`, Args: []any{re.ID, re.GroupID, re.PayerID, re.Amount, re.Description, re.Category, re.Currency, re.Frequency, re.NextDue, re.IsActive, re.CreatedAt, re.SplitMode, splitInputsJSON, re.AnchorDay},
		Scan: func(row pgx.Row) error { return row.Scan(&re.SplitEveryone) }})...)
}

// recurringPeople are the people a repeating expense puts money on.
func recurringPeople(re *models.RecurringExpense) []uuid.UUID {
	people := []uuid.UUID{re.PayerID}
	for _, si := range re.SplitInputs {
		people = append(people, si.UserID)
	}
	return people
}

// splitsEveryoneLivingSQL is true when a rule with split mode `mode` and
// split inputs `inputs` (jsonb) splits equally between everyone living in
// household `group` now: such a rule follows the household as people move
// in and out (D-62, recurring_expenses.split_everyone).
func splitsEveryoneLivingSQL(group, mode, inputs string) string {
	return `(` + mode + ` IN ('equal', 'evenly') AND jsonb_array_length(` + inputs + `::jsonb) > 0 AND NOT EXISTS (
			SELECT 1 FROM group_memberships gm
			WHERE gm.group_id = ` + group + ` AND gm.left_at IS NULL AND gm.role IN ('admin', 'member')
			  AND NOT ` + inputs + `::jsonb @> jsonb_build_array(jsonb_build_object('user_id', gm.user_id::text))))`
}

// GetRecurringExpenseByID retrieves a recurring expense by its ID.
func (r *FinanceRepo) GetRecurringExpenseByID(ctx context.Context, id uuid.UUID) (*models.RecurringExpense, error) {
	row := r.pool.QueryRow(ctx, `
		SELECT id, group_id, payer_id, amount, description, category, currency, frequency, next_due, is_active, created_at,
		       COALESCE(split_mode, 'payer_only'), COALESCE(split_inputs, '[]'::jsonb)::text, split_everyone,
		       anchor_day, household_time_zone(group_id)
		FROM recurring_expenses
		WHERE id = $1
	`, id)

	re := models.RecurringExpense{Read: &models.RecurringSchedule{}}
	var splitInputsJSON string
	err := row.Scan(&re.ID, &re.GroupID, &re.PayerID, &re.Amount, &re.Description, &re.Category, &re.Currency, &re.Frequency, &re.NextDue, &re.IsActive, &re.CreatedAt, &re.SplitMode, &splitInputsJSON, &re.SplitEveryone,
		&re.Read.AnchorDay, &re.Read.TimeZone)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, fmt.Errorf("recurring expense not found: %w", pgx.ErrNoRows)
		}
		return nil, err
	}
	re.Read.NextDue, re.Read.IsActive = re.NextDue, re.IsActive
	if err := json.Unmarshal([]byte(splitInputsJSON), &re.SplitInputs); err != nil {
		re.SplitInputs = []models.RecurringSplitInput{}
	}
	return &re, nil
}

// ListRecurringExpenses returns paginated recurring expenses for a group.
func (r *FinanceRepo) ListRecurringExpenses(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.RecurringExpense, error) {
	limit = clampLimit(limit)

	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, payer_id, amount, description, category, frequency, next_due, is_active, created_at, currency,
		       COALESCE(split_mode, 'payer_only'), COALESCE(split_inputs, '[]'::jsonb)::text, split_everyone
		FROM recurring_expenses
		WHERE group_id = $1
		ORDER BY next_due ASC, created_at ASC, id ASC
		LIMIT $2 OFFSET $3
	`, groupID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var result []models.RecurringExpense
	for rows.Next() {
		var re models.RecurringExpense
		var splitInputsJSON string
		if err := rows.Scan(&re.ID, &re.GroupID, &re.PayerID, &re.Amount, &re.Description, &re.Category, &re.Frequency, &re.NextDue, &re.IsActive, &re.CreatedAt, &re.Currency, &re.SplitMode, &splitInputsJSON, &re.SplitEveryone); err != nil {
			return nil, err
		}
		if err := json.Unmarshal([]byte(splitInputsJSON), &re.SplitInputs); err != nil {
			re.SplitInputs = []models.RecurringSplitInput{}
		}
		result = append(result, re)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return result, nil
}

// ListRecurringExpensesByDateRange returns active recurring expenses for a group with next_due in range.
func (r *FinanceRepo) ListRecurringExpensesByDateRange(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.RecurringExpense, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT id, group_id, payer_id, amount, description, category, frequency, next_due, is_active, created_at, currency,
		       COALESCE(split_mode, 'payer_only'), COALESCE(split_inputs, '[]'::jsonb)::text
		FROM recurring_expenses
		WHERE group_id = $1 AND is_active = true AND next_due >= $2 AND next_due < $3
		ORDER BY next_due ASC, created_at ASC
	`, groupID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var result []models.RecurringExpense
	for rows.Next() {
		var re models.RecurringExpense
		var splitInputsJSON string
		if err := rows.Scan(&re.ID, &re.GroupID, &re.PayerID, &re.Amount, &re.Description, &re.Category, &re.Frequency, &re.NextDue, &re.IsActive, &re.CreatedAt, &re.Currency, &re.SplitMode, &splitInputsJSON); err != nil {
			return nil, err
		}
		if err := json.Unmarshal([]byte(splitInputsJSON), &re.SplitInputs); err != nil {
			re.SplitInputs = []models.RecurringSplitInput{}
		}
		result = append(result, re)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return result, nil
}

// UpdateRecurringExpense updates an existing recurring expense.
//
// next_due changes only to a time still to come: the job charges a period
// once next_due has passed and then moves it on, so an earlier next_due (the
// app sends the one from the copy it opened on every edit) would charge that
// period again. A new day clears anchor_day, so the rule keeps the new one.
//
// Resuming a paused rule charges nothing for the periods it was paused: a
// next_due left in the past moves to the first period at or after now, on
// the rule's own day.
//
// What it decides from is re.Read, and a charge by the job lands wholly before
// or after: when the rule has moved on since re was read, or nobody read it,
// it is read again under a lock. re.NextDue is set to the stored value.
func (r *FinanceRepo) UpdateRecurringExpense(ctx context.Context, re *models.RecurringExpense) error {
	household := holdHousehold(re.GroupID, "", recurringPeople(re)...)
	if re.Read != nil {
		update, err := updateRecurring(re, *re.Read)
		if err != nil {
			return err
		}
		if err := trip.Save(ctx, r.pool, append(household, update)...); !errors.Is(err, errRuleMoved) {
			return err
		}
	}
	var now models.RecurringSchedule
	tx, err := hold(ctx, r.pool, household, func(tx pgx.Tx) []func(context.Context) error {
		return []func(context.Context) error{func(ctx context.Context) error {
			return tx.QueryRow(ctx, `
				SELECT next_due, anchor_day, is_active, household_time_zone(group_id)
				FROM recurring_expenses WHERE id = $1 FOR UPDATE`, re.ID).Scan(&now.NextDue, &now.AnchorDay, &now.IsActive, &now.TimeZone)
		}}
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("recurring expense not found: %w", pgx.ErrNoRows)
	}
	if err != nil {
		return err
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	update, err := updateRecurring(re, now)
	if err != nil {
		return err
	}
	return trip.Finish(ctx, tx, update)
}

// errRuleMoved: a repeating expense was charged, paused or edited between its
// read and its write.
var errRuleMoved = errors.New("the repeating expense moved on since it was read")

// updateRecurring writes re over the schedule it was read with, errRuleMoved
// when that is no longer the rule's.
func updateRecurring(re *models.RecurringExpense, read models.RecurringSchedule) (trip.Statement, error) {
	if re.SplitMode == "" {
		re.SplitMode = "payer_only"
	}
	if re.SplitInputs == nil {
		re.SplitInputs = []models.RecurringSplitInput{}
	}
	splitInputsJSON, err := json.Marshal(re.SplitInputs)
	if err != nil {
		return trip.Statement{}, fmt.Errorf("marshal split_inputs: %w", err)
	}

	now := time.Now()
	// The rule's day of the month is a day of the household's calendar.
	nextDue, anchorDay := read.NextDue.In(householdtime.Location(read.TimeZone)), read.AnchorDay
	switch {
	case re.NextDue.After(now) && !re.NextDue.Equal(read.NextDue):
		nextDue, anchorDay = re.NextDue, nil
	case re.IsActive && !read.IsActive && nextDue.Before(now):
		day := nextDue.Day()
		if anchorDay != nil {
			day = *anchorDay
		}
		for nextDue.Before(now) {
			if nextDue, err = recurringschedule.Next(re.Frequency, nextDue, day); err != nil {
				return trip.Statement{}, err
			}
		}
		anchorDay = &day
	}

	saved := oneRow(&re.SplitEveryone)
	// A rule that split between everyone stays so while it is still an
	// equal split between the same people: an older app sends back the
	// people it was saved with, who may not include a newcomer.
	return trip.Exactly(errRuleMoved, 1, func(rows pgx.Rows) error {
		if err := saved(rows); err != nil {
			return err
		}
		re.NextDue = nextDue
		return nil
	}, `
		UPDATE recurring_expenses
		SET payer_id = $1, amount = $2, description = $3, category = $4, currency = $5, frequency = $6,
		    next_due = $7, anchor_day = $8, is_active = $9, split_mode = $10, split_inputs = $11::jsonb,
		    split_everyone = `+splitsEveryoneLivingSQL("recurring_expenses.group_id", "$10", "$11")+`
		      OR (split_everyone AND $10 IN ('equal', 'evenly')
		          AND (SELECT COALESCE(array_agg(x->>'user_id' ORDER BY x->>'user_id'), '{}') FROM jsonb_array_elements(recurring_expenses.split_inputs) x)
		            = (SELECT COALESCE(array_agg(x->>'user_id' ORDER BY x->>'user_id'), '{}') FROM jsonb_array_elements($11::jsonb) x))
		WHERE id = $12 AND next_due = $13 AND anchor_day IS NOT DISTINCT FROM $14 AND is_active = $15
		RETURNING split_everyone`,
		re.PayerID, re.Amount, re.Description, re.Category, re.Currency, re.Frequency, nextDue, anchorDay, re.IsActive, re.SplitMode, splitInputsJSON, re.ID,
		read.NextDue, read.AnchorDay, read.IsActive), nil
}

// DeleteRecurringExpense removes a recurring expense by ID.
func (r *FinanceRepo) DeleteRecurringExpense(ctx context.Context, id uuid.UUID) error {
	cmd, err := r.pool.Exec(ctx, `DELETE FROM recurring_expenses WHERE id = $1`, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return fmt.Errorf("recurring expense not found: %w", pgx.ErrNoRows)
	}
	return nil
}

// GetSplitByID retrieves a split by its ID.
// GetGroupBalanceAggregates returns per-user aggregate balance components for a
// group using a single SQL query instead of loading every row into memory.
//
// The aggregation replicates calculateBalances semantics exactly:
//   - ExpensePaid: total of expenses where the user is the payer
//   - SplitOwed:   total of the user's split amounts (IsSettled is ignored)
//   - SettledOut:  total settlements where the user is from_user_id
//   - SettledIn:   total settlements where the user is to_user_id
//
// The caller maps these into BalanceEntry:
//
//	Paid  = ExpensePaid + SettledOut
//	Owed  = SplitOwed  + SettledIn
//	Total = Paid - Owed
func (r *FinanceRepo) GetGroupBalanceAggregates(ctx context.Context, groupID uuid.UUID) ([]models.BalanceAggregate, error) {
	rows, err := r.pool.Query(ctx, `
		WITH expense_paid AS (
			SELECT payer_id AS user_id, SUM(base_amount) AS total
			FROM expenses
			WHERE group_id = $1
			GROUP BY payer_id
		),
		-- The household's splits through idx_splits_group_user.
		split_owed AS (
			SELECT user_id, SUM(amount) AS total
			FROM splits
			WHERE group_id = $1
			GROUP BY user_id
		),
		settled_out AS (
			SELECT from_user_id AS user_id, SUM(amount) AS total
			FROM settlements
			WHERE group_id = $1 AND status = 'confirmed'
			GROUP BY from_user_id
		),
		settled_in AS (
			SELECT to_user_id AS user_id, SUM(amount) AS total
			FROM settlements
			WHERE group_id = $1 AND status = 'confirmed'
			GROUP BY to_user_id
		),
		-- Everyone who paid, owes, or took part in a confirmed settlement.
		all_users AS (
			SELECT user_id FROM expense_paid
			UNION SELECT user_id FROM split_owed
			UNION SELECT user_id FROM settled_out
			UNION SELECT user_id FROM settled_in
		)
		SELECT
			u.user_id,
			COALESCE(ep.total, 0) AS expense_paid,
			COALESCE(so.total, 0) AS split_owed,
			COALESCE(sout.total, 0) AS settled_out,
			COALESCE(sin.total, 0) AS settled_in
		FROM all_users u
		LEFT JOIN expense_paid ep   ON ep.user_id   = u.user_id
		LEFT JOIN split_owed so     ON so.user_id    = u.user_id
		LEFT JOIN settled_out sout  ON sout.user_id  = u.user_id
		LEFT JOIN settled_in  sin   ON sin.user_id   = u.user_id
		ORDER BY u.user_id ASC
	`, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var aggregates []models.BalanceAggregate
	for rows.Next() {
		var agg models.BalanceAggregate
		if err := rows.Scan(&agg.UserID, &agg.ExpensePaid, &agg.SplitOwed, &agg.SettledOut, &agg.SettledIn); err != nil {
			return nil, err
		}
		aggregates = append(aggregates, agg)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return aggregates, nil
}

func (r *FinanceRepo) GetSplitByID(ctx context.Context, id uuid.UUID) (*models.Split, error) {
	row := r.pool.QueryRow(ctx, `
		SELECT id, expense_id, user_id, amount, is_settled, created_at
		FROM splits
		WHERE id = $1
	`, id)
	var s models.Split
	err := row.Scan(&s.ID, &s.ExpenseID, &s.UserID, &s.Amount, &s.IsSettled, &s.CreatedAt)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, fmt.Errorf("split not found: %w", pgx.ErrNoRows)
		}
		return nil, err
	}
	return &s, nil
}

// GetSettlementByID retrieves a settlement by its ID.
func (r *FinanceRepo) GetSettlementByID(ctx context.Context, id uuid.UUID) (*models.Settlement, error) {
	row := r.pool.QueryRow(ctx, `
		SELECT id, group_id, from_user_id, to_user_id, amount, status, created_by, responded_at, created_at
		FROM settlements
		WHERE id = $1
	`, id)
	var s models.Settlement
	err := row.Scan(&s.ID, &s.GroupID, &s.FromUserID, &s.ToUserID, &s.Amount, &s.Status, &s.CreatedBy, &s.RespondedAt, &s.CreatedAt)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, fmt.Errorf("settlement not found: %w", pgx.ErrNoRows)
		}
		return nil, err
	}
	return &s, nil
}

// CreateExpenseAhead is CreateExpenseWithSplits for by, together with what has
// to hold for it (see ahead): by and everyone in it live there, and the
// household counts in e.BaseCurrency.
func (r *FinanceRepo) CreateExpenseAhead(ctx context.Context, by uuid.UUID, e *models.Expense, splits []models.Split) error {
	people := expensePeople(e, splits)
	statements := append([]trip.Statement{liveIn(e.GroupID, append(people, by)...)}, holdHousehold(e.GroupID, e.BaseCurrency, people...)...)
	return ahead(ctx, r.pool, append(statements, insertingExpense(e, splits)...)...)
}

// DeleteExpenseAhead is DeleteExpense of one without receipts by someone who
// lives there and added it, or whose money is in it, together with what has to
// hold for it (see ahead). It answers with its household and the lists whose
// lines it covered.
func (r *FinanceRepo) DeleteExpenseAhead(ctx context.Context, by, id uuid.UUID) (groupID uuid.UUID, freed []uuid.UUID, err error) {
	return groupID, freed, ahead(ctx, r.pool,
		trip.Exactly(trip.ErrWaits, 1, oneRow(&groupID), `
			SELECT e.group_id FROM expenses e
			WHERE e.id = $1 AND `+livesIn("$2", "e.group_id")+`
				AND (e.created_by = $2 OR e.payer_id = $2 OR EXISTS (SELECT 1 FROM splits s WHERE s.expense_id = e.id AND s.user_id = $2))
				AND NOT EXISTS (SELECT 1 FROM expense_attachments a WHERE a.expense_id = e.id)
			FOR UPDATE OF e`, id, by),
		trip.Statement{SQL: listsChargedIn, Args: []any{id}, Rows: func(rows pgx.Rows) (err error) {
			freed, err = pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
			return err
		}},
		trip.Statement{SQL: deleteSplits, Args: []any{id}},
		trip.Statement{SQL: noteExpenseDeleted, Args: []any{id, by}},
		trip.Statement{SQL: deleteExpense, Args: []any{id}})
}

const (
	listsChargedIn = `
		SELECT DISTINCT list_id FROM list_items WHERE generated_expense_id = $1 AND deleted_at IS NULL`
	deleteSplits       = `DELETE FROM splits WHERE expense_id = $1`
	noteExpenseDeleted = `
		INSERT INTO expense_deletions (expense_id, group_id, description, amount, currency, payer_id, expense_created_at, deleted_by)
		SELECT id, group_id, description, amount, currency, payer_id, created_at, $2 FROM expenses WHERE id = $1`
	deleteExpense = `DELETE FROM expenses WHERE id = $1`
)

// CreateExpenseWithSplits inserts an expense and its splits atomically.
func (r *FinanceRepo) CreateExpenseWithSplits(ctx context.Context, e *models.Expense, splits []models.Split) error {
	insert := insertingExpense(e, splits)
	if e.BaseCurrency != "" {
		insert = append(holdHousehold(e.GroupID, e.BaseCurrency, expensePeople(e, splits)...), insert...)
	}
	return trip.Save(ctx, r.pool, insert...)
}

// insertingExpense is e and its splits as new ones.
func insertingExpense(e *models.Expense, splits []models.Split) []trip.Statement {
	if e.ID == uuid.Nil {
		e.ID = uuid.New()
	}
	now := time.Now().UTC()
	e.CreatedAt = now
	e.UpdatedAt = now
	for i := range splits {
		s := &splits[i]
		if s.ID == uuid.Nil {
			s.ID = uuid.New()
		}
		s.ExpenseID = e.ID
		s.CreatedAt = now
	}
	return append([]trip.Statement{{SQL: `
		INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at, created_by)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)
	`, Args: []any{e.ID, e.GroupID, e.PayerID, e.Amount, e.BaseAmount, e.FxRate, e.Description, e.Category, e.Currency, e.Notes, e.Date, e.CreatedAt, e.UpdatedAt, e.CreatedBy}}},
		insertingSplits(splits)...)
}
