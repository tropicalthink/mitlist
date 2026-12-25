package services

import (
	"context"
	"errors"
	"math"
	"math/big"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// FinanceService implements business logic for expenses, splits, settlements
// and recurring expenses with permission checks and known bug fixes.
type FinanceService struct {
	financeRepo repositories.FinanceRepoIface
	groupRepo   repositories.GroupRepo
	dispatcher  NotificationDispatcher // optional; nil disables persist+push dispatch
	hub         *sse.Hub               // optional; nil disables SSE broadcasts
	attachments attachmentDeleter      // optional; nil leaves a deleted expense's receipts stored
	users       userLanguageReader     // optional; nil writes amounts in English
}

// userLanguageReader reads the app language a person last reported, so an
// amount in their notification reads the way they write money.
type userLanguageReader interface {
	GetByID(ctx context.Context, id uuid.UUID) (*models.User, error)
}

// SetUsers lets notifications write amounts in each recipient's language.
func (s *FinanceService) SetUsers(u userLanguageReader) { s.users = u }

// attachmentDeleter deletes attachments with their files and their share of
// the household's storage (AttachmentService).
type attachmentDeleter interface {
	DeleteOrphaned(ctx context.Context, groupID uuid.UUID, ids []uuid.UUID) error
}

// ExpenseSplitInput describes one requested participant share for an expense.
type ExpenseSplitInput struct {
	UserID     uuid.UUID
	Amount     int64
	Shares     int64
	Percentage int64
}

// NewFinanceService creates a new FinanceService.
func NewFinanceService(financeRepo repositories.FinanceRepoIface, groupRepo repositories.GroupRepo) *FinanceService {
	return &FinanceService{
		financeRepo: financeRepo,
		groupRepo:   groupRepo,
	}
}

// SetDispatcher injects the notification dispatcher for persist+push broadcasts.
func (s *FinanceService) SetDispatcher(d NotificationDispatcher) { s.dispatcher = d }

// SetHub injects the SSE hub for real-time event broadcasts.
func (s *FinanceService) SetHub(h *sse.Hub) { s.hub = h }

// SetAttachments injects the attachment service that deletes the receipts a
// deleted expense leaves behind.
func (s *FinanceService) SetAttachments(a attachmentDeleter) { s.attachments = a }

func (s *FinanceService) requireMember(ctx context.Context, groupID, userID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

// readAccess lets in a member of the household and, for their own money
// only, someone who used to live there (D-82): former is true for them, and
// the caller shows them only the expenses and payments they are in.
func (s *FinanceService) readAccess(ctx context.Context, groupID, userID uuid.UUID) (former bool, err error) {
	err = s.requireMember(ctx, groupID, userID)
	if err == nil || !errors.Is(err, api.ErrPermissionDenied) {
		return false, err
	}
	if _, pastErr := s.groupRepo.GetPastMembership(ctx, groupID, userID); pastErr == nil {
		return true, nil
	} else if !errors.Is(pastErr, pgx.ErrNoRows) && !isNotFound(pastErr) {
		return false, pastErr
	}
	return false, err
}

// inExpense reports whether userID's money is in the expense: they paid it
// or share it.
func (s *FinanceService) inExpense(ctx context.Context, expense *models.Expense, userID uuid.UUID) (bool, error) {
	if expense.PayerID == userID {
		return true, nil
	}
	splits, err := s.financeRepo.ListSplitsByExpense(ctx, expense.ID)
	if err != nil {
		return false, err
	}
	for _, sp := range splits {
		if sp.UserID == userID {
			return true, nil
		}
	}
	return false, nil
}

// requireInExpense refuses unless userID's money is in the expense.
func (s *FinanceService) requireInExpense(ctx context.Context, expense *models.Expense, userID uuid.UUID) error {
	in, err := s.inExpense(ctx, expense, userID)
	if err != nil {
		return err
	}
	if !in {
		return &api.PermissionDeniedError{Message: "only the people in this expense can change it"}
	}
	return nil
}

// requireMembers fails with a validation error unless everyone in userIDs is
// a member of the household. It reads the household's members once, so an
// expense shared by a whole hall costs one query, not one per person.
func (s *FinanceService) requireMembers(ctx context.Context, groupID uuid.UUID, userIDs []uuid.UUID) error {
	if len(userIDs) == 0 {
		return nil
	}
	members, err := s.groupRepo.ListMembershipsByGroup(ctx, groupID)
	if err != nil {
		return err
	}
	return requireAmong(members, userIDs)
}

func requireAmong(members []models.GroupMembership, userIDs []uuid.UUID) error {
	in := make(map[uuid.UUID]bool, len(members))
	for i := range members {
		if isGroupMember(&members[i]) {
			in[members[i].UserID] = true
		}
	}
	for _, id := range userIDs {
		if !in[id] {
			return &api.ValidationError{Message: "split user must be a member of this group"}
		}
	}
	return nil
}

// ------------------------------------------------------------------
// Expenses
// ------------------------------------------------------------------

// CreateExpense creates an expense and optionally generates equal splits.
// It fixes the ZERO-SUM bug by auto-settling the payer's split and the
// EQUAL split bug with deterministic penny distribution by user_id ASC.
func (s *FinanceService) CreateExpense(ctx context.Context, userID uuid.UUID, expense *models.Expense, splitUserIDs []uuid.UUID) error {
	inputs := make([]ExpenseSplitInput, 0, len(splitUserIDs))
	for _, splitUserID := range splitUserIDs {
		inputs = append(inputs, ExpenseSplitInput{UserID: splitUserID})
	}
	return s.CreateExpenseWithSplitMode(ctx, userID, expense, "equal", inputs)
}

// CreateExpenseWithSplitMode creates an expense using equal, exact amount,
// percentage, or share-based splitting. Final split amounts are persisted so
// balance math remains simple and deterministic.
// listItemCharger is the finance repository's part that marks list items
// as charged in an expense (FinanceRepo has it; test fakes need not).
type listItemCharger interface {
	MarkListItemsCharged(ctx context.Context, groupID, expenseID uuid.UUID, itemIDs []uuid.UUID) ([]uuid.UUID, error)
	ListsChargedIn(ctx context.Context, expenseID uuid.UUID) ([]uuid.UUID, error)
}

// maxChargedListItems bounds one expense's list items (a trip's ticks).
const maxChargedListItems = 500

// ChargeListItems links a new expense to the list lines it paid for: the
// shopping trip's "Add expense" (plans/072 thread 2). Each priced line of the
// household that no expense covers yet is marked with it, so a later "Split
// this shop" on that list charges only what was added since. The caller has
// just created the expense as a member. It finishes when the phone has gone:
// the retry is answered with the expense, so nothing else would mark them.
func (s *FinanceService) ChargeListItems(ctx context.Context, expense *models.Expense, itemIDs []uuid.UUID) error {
	charger, ok := s.financeRepo.(listItemCharger)
	if !ok || len(itemIDs) == 0 {
		return nil
	}
	if len(itemIDs) > maxChargedListItems {
		itemIDs = itemIDs[:maxChargedListItems]
	}
	lists, err := charger.MarkListItemsCharged(context.WithoutCancel(ctx), expense.GroupID, expense.ID, itemIDs)
	publishListItemsCharged(ctx, s.hub, expense.GroupID, lists...)
	return err
}

func (s *FinanceService) CreateExpenseWithSplitMode(ctx context.Context, userID uuid.UUID, expense *models.Expense, splitMode string, splitInputs []ExpenseSplitInput) error {
	return orOnceMore(func() error { return s.createExpense(ctx, userID, expense, splitMode, splitInputs) })
}

// createExpenseAhead makes an expense in the household's own currency between
// people who live there, which nearly every one is, in one round trip. Whether
// it is one the database says (trip.ErrWaits).
func (s *FinanceService) createExpenseAhead(ctx context.Context, userID uuid.UUID, expense *models.Expense, splitMode string, splitInputs []ExpenseSplitInput) error {
	made := *expense
	if made.ID = replay.Next(ctx, "expense"); made.ID == uuid.Nil || made.Currency == "" || checkAmount(made.Amount) != nil {
		return trip.ErrWaits
	}
	made.BaseCurrency, made.BaseAmount, made.FxRate = made.Currency, made.Amount, 1
	splits, err := buildSplits(made.BaseAmount, made.PayerID, splitMode, splitInputs)
	if err != nil {
		return trip.ErrWaits
	}
	addedBy(&made, userID)
	if err := s.financeRepo.CreateExpenseAhead(ctx, userID, &made, splits); err != nil {
		return err
	}
	made.Splits = splits
	*expense = made
	s.ExpenseCreated(ctx, userID, expense)
	return nil
}

func addedBy(expense *models.Expense, userID uuid.UUID) {
	if expense.CreatedBy == nil && userID != expense.PayerID {
		expense.CreatedBy = &userID
	}
}

func (s *FinanceService) createExpense(ctx context.Context, userID uuid.UUID, expense *models.Expense, splitMode string, splitInputs []ExpenseSplitInput) error {
	if err := s.createExpenseAhead(ctx, userID, expense, splitMode, splitInputs); !errors.Is(err, trip.ErrWaits) {
		return err
	}
	var members []models.GroupMembership
	err := trip.Together(ctx,
		func(ctx context.Context) error { return s.requireMember(ctx, expense.GroupID, userID) },
		func(ctx context.Context) error { return s.checkPayer(ctx, expense.GroupID, &expense.PayerID, nil) },
		func(ctx context.Context) error {
			if err := checkAmount(expense.Amount); err != nil {
				return err
			}
			if expense.Currency == "" {
				return api.ErrValidation
			}
			group, err := s.groupRepo.GetGroupByID(ctx, expense.GroupID)
			if err != nil {
				return err
			}
			return normalizeBaseAmount(expense, group)
		},
		func(ctx context.Context) (err error) {
			if len(splitInputs) > 0 {
				members, err = s.groupRepo.ListMembershipsByGroup(ctx, expense.GroupID)
			}
			return err
		})
	if err != nil {
		return err
	}

	splits, err := buildSplits(expense.BaseAmount, expense.PayerID, splitMode, splitInputs)
	if err != nil {
		return err
	}
	if splits, err = s.splitsOfMembers(ctx, expense.GroupID, expense.PayerID, splits, members); err != nil {
		return err
	}
	if done, err := createOnce(ctx, "expense", &expense.ID, func(id uuid.UUID) error {
		made, err := s.financeRepo.GetExpenseByID(ctx, id)
		if err != nil {
			return err
		}
		if made.Splits, err = s.financeRepo.ListSplitsByExpense(ctx, id); err != nil {
			return err
		}
		*expense = *made
		s.publishFinanceEvent("expense:created", expense.GroupID, expense.ID, "expense_id")
		return nil
	}); done || err != nil {
		return err
	}
	addedBy(expense, userID)
	if err := s.financeRepo.CreateExpenseWithSplits(ctx, expense, splits); err != nil {
		if errors.Is(err, repositories.ErrHouseholdCurrencyChanged) {
			return &api.ConflictError{Message: "the household currency just changed; add the expense again"}
		}
		return moneyWriteError(err)
	}
	expense.Splits = splits
	s.ExpenseCreated(ctx, userID, expense)
	return nil
}

// EqualExpense is an expense of amount in group's currency, paid by payer, one
// of members, and split equally between them all. It is made, not saved: who
// saves it calls ExpenseCreated then.
func (s *FinanceService) EqualExpense(payer uuid.UUID, amount int64, group *models.Group, members []models.GroupMembership) (*models.Expense, []models.Split, error) {
	if err := checkAmount(amount); err != nil {
		return nil, nil, err
	}
	inputs := make([]ExpenseSplitInput, len(members))
	for i, m := range members {
		inputs[i] = ExpenseSplitInput{UserID: m.UserID}
	}
	splits, err := buildSplits(amount, payer, "equal", inputs)
	if err != nil {
		return nil, nil, err
	}
	return &models.Expense{
		GroupID:      group.ID,
		PayerID:      payer,
		Amount:       amount,
		Currency:     group.Currency,
		BaseAmount:   amount,
		BaseCurrency: group.Currency,
		FxRate:       1,
		Date:         time.Now().UTC(),
		Splits:       splits,
	}, splits, nil
}

// ExpenseCreated tells the household's open apps, and the people in expense,
// that userID has added it. It is saved, with its splits.
func (s *FinanceService) ExpenseCreated(ctx context.Context, userID uuid.UUID, expense *models.Expense) {
	s.publishFinanceEvent("expense:created", expense.GroupID, expense.ID, "expense_id")
	if s.dispatcher == nil || expense.ID == uuid.Nil {
		return
	}
	splitUsers := make([]uuid.UUID, len(expense.Splits))
	for i, split := range expense.Splits {
		splitUsers[i] = split.UserID
	}
	s.tellOfExpense(ctx, *expense, userID, splitUsers)
}

// tellOfExpense tells the people in a new expense about it.
func (s *FinanceService) tellOfExpense(ctx context.Context, expense models.Expense, userID uuid.UUID, splitUsers []uuid.UUID) {
	tellAfter(ctx, userID, func(ctx context.Context) {
		actorName := s.memberDisplayName(ctx, expense.GroupID, userID)
		householdName := s.householdName(ctx, expense.GroupID)
		notifPayload := models.NotificationPayload{
			Screen:     models.ScreenExpenseDetail,
			EntityType: models.EntityTypeExpense,
			ID:         expense.ID.String(),
			GroupID:    expense.GroupID.String(),
			ActorName:  actorName,
			EntityName: expense.Description,
			Copy: models.NewNotificationCopy(models.NotificationTemplateExpenseCreated, map[string]string{
				"actor_name":   actorName,
				"expense_name": expense.Description,
				"group_name":   householdName,
			}),
			// An expense is news to the people in it, not to the whole house.
			Recipients: append([]uuid.UUID{expense.PayerID}, splitUsers...),
		}
		_ = s.dispatcher.DispatchToGroup(ctx, expense.GroupID, userID, models.NotificationTypeExpenseCreated,
			"Expense added", actorName+" added "+expense.Description+" in "+householdName+".", notifPayload)
	})
}

// moneyWriteError answers money put on a guest who has just turned out to be
// another member ("That was me") as a conflict: the phone sending it has not
// heard of the merge yet.
func moneyWriteError(err error) error {
	if errors.Is(err, repositories.ErrMemberMerged) {
		return &api.ConflictError{Message: "a guest in this is another member now; choose them instead", Reason: "member_merged"}
	}
	return err
}

// shareWriteError answers a share changed while someone edited the expense.
func shareWriteError(err error) error {
	switch {
	case errors.Is(err, repositories.ErrExpenseChanged):
		return &api.ConflictError{Message: "someone changed this expense meanwhile; load it again", Reason: "expense_changed"}
	case errors.Is(err, pgx.ErrNoRows):
		return api.ErrNotFound
	}
	return moneyWriteError(err)
}

// checkPayer applies the payer rule of one-off and recurring expenses alike:
// any member may name any member as the payer (D-82). The payer is in the
// expense, so they are told of it and may change or delete it.
// A guest who is another member now is replaced by them in payer.
// members are who lives there, nil when nobody read that yet.
func (s *FinanceService) checkPayer(ctx context.Context, groupID uuid.UUID, payer *uuid.UUID, members []models.GroupMembership) error {
	if requireAmong(members, []uuid.UUID{*payer}) == nil {
		return nil
	}
	now, err := memberNamed(ctx, s.groupRepo, groupID, *payer)
	if err != nil {
		if errors.Is(err, api.ErrPermissionDenied) {
			return &api.ValidationError{Message: "payer must be a member of this group"}
		}
		return err
	}
	*payer = now
	return nil
}

// splitsOfMembers is splits with everyone in them a member of the household.
// The share of a guest who is another member now is that member's, on top of
// their own, as the merge does with the expenses it finds.
// members are who lives there, nil when nobody read that yet.
func (s *FinanceService) splitsOfMembers(ctx context.Context, groupID, payerID uuid.UUID, splits []models.Split, members []models.GroupMembership) ([]models.Split, error) {
	people := make([]uuid.UUID, len(splits))
	for i, split := range splits {
		people[i] = split.UserID
	}
	var err error
	if members != nil {
		err = requireAmong(members, people)
	} else {
		err = s.requireMembers(ctx, groupID, people)
	}
	var stranger *api.ValidationError
	if err == nil || !errors.As(err, &stranger) {
		return splits, err
	}
	out := make([]models.Split, 0, len(splits))
	for _, split := range splits {
		now, named := memberNamed(ctx, s.groupRepo, groupID, split.UserID)
		if errors.Is(named, api.ErrPermissionDenied) {
			return nil, err
		}
		if named != nil {
			return nil, named
		}
		split.UserID = now
		split.IsSettled = now == payerID
		if i := slices.IndexFunc(out, func(o models.Split) bool { return o.UserID == now }); i >= 0 {
			out[i].Amount += split.Amount
			continue
		}
		out = append(out, split)
	}
	return out, nil
}

// orOnceMore runs write, a whole create or edit, and again when a merge came
// in between its checks and its write: it names the member the second time.
func orOnceMore(write func() error) error {
	err := write()
	if mergedMeanwhile(err) {
		return write()
	}
	return err
}

func mergedMeanwhile(err error) bool {
	var conflict *api.ConflictError
	return errors.As(err, &conflict) && conflict.Reason == "member_merged"
}

// normalizeBaseAmount converts the expense's entered amount into the group's
// base currency, capturing the FX rate. When the expense currency matches the
// group's base currency the rate is forced to 1 and base_amount = amount. For a
// foreign currency a positive FxRate is required and
// base_amount = round(amount * fx_rate). The integer BaseAmount is the stored
// truth used by all balance math; FxRate is retained for display only.
func normalizeBaseAmount(expense *models.Expense, group *models.Group) error {
	expense.BaseCurrency = group.Currency
	if expense.Currency == group.Currency {
		expense.FxRate = 1
		expense.BaseAmount = expense.Amount
		return nil
	}
	if expense.FxRate <= 0 {
		return api.ErrValidation
	}
	base := math.Round(float64(expense.Amount) * expense.FxRate)
	if base > maxAmount {
		return errAmountTooLarge
	}
	expense.BaseAmount = int64(base)
	return nil
}

// maxAmount is the most one expense, share, payment or repeating bill may be,
// in cents: far past any household's, in any currency, and small enough that
// years of them add up without passing an int64 or what a browser counts
// exactly. One past it would leave the household's balances unreadable.
const maxAmount = 10_000_000_000_000

var errAmountTooLarge = &api.ValidationError{Field: "amount", Message: "the amount is too large"}

func checkAmount(cents int64) error {
	if cents <= 0 {
		return api.ErrValidation
	}
	if cents > maxAmount {
		return errAmountTooLarge
	}
	return nil
}

// GetExpense returns an expense by ID.
func (s *FinanceService) GetExpense(ctx context.Context, userID, expenseID uuid.UUID) (*models.Expense, error) {
	expense, err := s.financeRepo.GetExpenseByID(ctx, expenseID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	former, err := s.readAccess(ctx, expense.GroupID, userID)
	if err != nil {
		return nil, err
	}
	if former {
		if err := s.requireInExpense(ctx, expense, userID); err != nil {
			return nil, err
		}
	}
	return expense, nil
}

// splitsPager reads the splits of a page of expenses without being told
// which expenses are on it, so both are asked together.
type splitsPager interface {
	ListSplitsOfPage(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Split, error)
}

// ListExpenses returns paginated expenses for a group: all of them to a
// member, to someone who used to live there only those they are in (D-82).
func (s *FinanceService) ListExpenses(ctx context.Context, userID, groupID uuid.UUID, limit, offset int) ([]models.Expense, error) {
	former, err := s.readAccess(ctx, groupID, userID)
	if err != nil {
		return nil, err
	}
	var expenses []models.Expense
	var splits []models.Split
	pages, ok := s.financeRepo.(splitsPager)
	if ok && !former {
		err = trip.Together(ctx,
			func(ctx context.Context) (err error) {
				expenses, err = s.financeRepo.ListExpensesByGroup(ctx, groupID, limit, offset)
				return err
			},
			func(ctx context.Context) (err error) {
				splits, err = pages.ListSplitsOfPage(ctx, groupID, limit, offset)
				return err
			})
	} else if former {
		expenses, err = s.financeRepo.ListExpensesInvolving(ctx, groupID, userID, limit, offset)
	} else {
		expenses, err = s.financeRepo.ListExpensesByGroup(ctx, groupID, limit, offset)
	}
	if err != nil || len(expenses) == 0 {
		return expenses, err
	}
	if splits == nil {
		ids := make([]uuid.UUID, len(expenses))
		for i := range expenses {
			ids[i] = expenses[i].ID
		}
		if splits, err = s.financeRepo.ListSplitsByExpenseIDs(ctx, ids); err != nil {
			return nil, err
		}
	}
	byExpense := make(map[uuid.UUID][]models.Split, len(expenses))
	for _, split := range splits {
		byExpense[split.ExpenseID] = append(byExpense[split.ExpenseID], split)
	}
	for i := range expenses {
		expenses[i].Splits = byExpense[expenses[i].ID]
	}
	return expenses, nil
}

// ListAllExpenses returns the full group expense ledger for exports.
func (s *FinanceService) ListAllExpenses(ctx context.Context, userID, groupID uuid.UUID) ([]models.Expense, error) {
	if err := s.requireMember(ctx, groupID, userID); err != nil {
		return nil, err
	}
	return s.financeRepo.ListAllExpensesByGroup(ctx, groupID)
}

// ExpenseExportRow is one expense as the CSV export writes it, for a
// spreadsheet: the day in the household's time zone, the amount in the
// currency's units and the payer by name.
type ExpenseExportRow struct {
	Date        string
	Description string
	Category    string
	Amount      string
	Currency    string
	PaidBy      string
	Notes       string
}

// ExportExpenses returns the household's whole ledger as export rows.
func (s *FinanceService) ExportExpenses(ctx context.Context, userID, groupID uuid.UUID) ([]ExpenseExportRow, error) {
	expenses, err := s.ListAllExpenses(ctx, userID, groupID)
	if err != nil {
		return nil, err
	}
	zone, err := s.groupRepo.HouseholdTimeZone(ctx, groupID)
	if err != nil {
		return nil, err
	}
	profiles, err := s.groupRepo.ListMemberProfilesByGroup(ctx, groupID)
	if err != nil {
		return nil, err
	}
	names := make(map[uuid.UUID]string, len(profiles))
	for _, p := range profiles {
		names[p.UserID] = p.DisplayName
	}
	loc := householdtime.Location(zone)
	rows := make([]ExpenseExportRow, 0, len(expenses))
	for _, e := range expenses {
		rows = append(rows, ExpenseExportRow{
			Date:        e.Date.In(loc).Format(time.DateOnly),
			Description: e.Description,
			Category:    e.Category,
			Amount:      decimalAmount(e.Amount, e.Currency),
			Currency:    e.Currency,
			PaidBy:      names[e.PayerID],
			Notes:       e.Notes,
		})
	}
	return rows, nil
}

// decimalAmount writes minor units as a plain decimal a spreadsheet reads as
// a number ("42.50"), whole units for a currency without minor units.
func decimalAmount(cents int64, currency string) string {
	sign := ""
	if cents < 0 {
		sign, cents = "-", -cents
	}
	if zeroDecimalCurrencies[strings.ToUpper(strings.TrimSpace(currency))] {
		return sign + strconv.FormatInt((cents+50)/100, 10)
	}
	return sign + strconv.FormatInt(cents/100, 10) + "." + leftPad2(cents%100)
}

// GetFinanceSummary returns the canonical group balance and reimbursement view.
// It uses a single aggregate SQL query instead of loading all historical rows.
//
// Someone who used to live there (D-82) sees only their own balance, the
// balances of the people the Money tab pairs them with, and those pairings.
func (s *FinanceService) GetFinanceSummary(ctx context.Context, userID, groupID uuid.UUID) (*models.FinanceSummary, error) {
	former, err := s.readAccess(ctx, groupID, userID)
	if err != nil {
		return nil, err
	}

	var aggregates []models.BalanceAggregate
	var profiles []models.GroupMemberProfile
	err = trip.Together(ctx, func(ctx context.Context) (err error) {
		aggregates, err = s.financeRepo.GetGroupBalanceAggregates(ctx, groupID)
		return err
	}, func(ctx context.Context) (err error) {
		profiles, err = s.groupRepo.ListMemberProfilesByGroup(ctx, groupID)
		return err
	})
	if err != nil {
		return nil, err
	}
	summary := financeSummary(aggregates, profiles)
	if former {
		summary = ownMoneyOnly(summary, userID)
	}
	return summary, nil
}

// ownMoneyOnly keeps of a household's summary what a former member may see:
// their own balance and who settles it with them. Others' balances, which
// hold money that is none of theirs, are left out.
func ownMoneyOnly(summary *models.FinanceSummary, userID uuid.UUID) *models.FinanceSummary {
	reimbursements := []models.ReimbursementSuggestion{}
	for _, r := range summary.Reimbursements {
		if r.FromUserID == userID || r.ToUserID == userID {
			reimbursements = append(reimbursements, r)
		}
	}
	balances := []models.BalanceEntry{}
	for _, b := range summary.Balances {
		if b.UserID == userID {
			balances = append(balances, b)
		}
	}
	return &models.FinanceSummary{Balances: balances, Reimbursements: reimbursements}
}

// FormerHouseholds lists the households userID used to live in and still has
// money in, each with the people they have money with there (D-82).
func (s *FinanceService) FormerHouseholds(ctx context.Context, userID uuid.UUID) ([]models.FormerHousehold, error) {
	households, err := s.groupRepo.ListFormerHouseholds(ctx, userID)
	if err != nil {
		return nil, err
	}
	for i := range households {
		people, err := s.groupRepo.ListMoneyPeople(ctx, households[i].GroupID, userID)
		if err != nil {
			return nil, err
		}
		households[i].People = people
	}
	if households == nil {
		households = []models.FormerHousehold{}
	}
	return households, nil
}

// BalancesOf is what GetFinanceSummary reads of a household's money, for a
// caller that reads the member profiles itself (the widget snapshot) and
// puts the two together with financeSummary.
func (s *FinanceService) BalancesOf(ctx context.Context, userID, groupID uuid.UUID) ([]models.BalanceAggregate, error) {
	if err := s.requireMember(ctx, groupID, userID); err != nil {
		return nil, err
	}
	return s.financeRepo.GetGroupBalanceAggregates(ctx, groupID)
}

func financeSummary(aggregates []models.BalanceAggregate, profiles []models.GroupMemberProfile) *models.FinanceSummary {
	balances := balancesFromAggregates(aggregates)
	applyDisplayNames(balances, profiles)
	return &models.FinanceSummary{
		Balances:       balances,
		Reimbursements: suggestReimbursements(balances),
	}
}

// balancesFromAggregates converts database aggregates into BalanceEntry slice
// using the same semantics as calculateBalances:
//
//	Paid  = ExpensePaid + SettledOut  (payer credits + settlements sent)
//	Owed  = SplitOwed  + SettledIn   (split debits  + settlements received)
//	Total = Paid - Owed
//
// Sort order: UserID.String() ascending — matches calculateBalances.
func balancesFromAggregates(aggregates []models.BalanceAggregate) []models.BalanceEntry {
	balances := make([]models.BalanceEntry, 0, len(aggregates))
	for _, agg := range aggregates {
		paid := agg.ExpensePaid + agg.SettledOut
		owed := agg.SplitOwed + agg.SettledIn
		balances = append(balances, models.BalanceEntry{
			UserID: agg.UserID,
			Paid:   paid,
			Owed:   owed,
			Total:  paid - owed,
		})
	}
	// The SQL query returns rows ORDER BY user_id ASC, which is uuid string sort.
	// UUIDs are stored as bytes in PostgreSQL; to guarantee identical ordering
	// with calculateBalances (which sorts on uuid.String()), we re-sort here.
	sort.Slice(balances, func(i, j int) bool {
		return balances[i].UserID.String() < balances[j].UserID.String()
	})
	return balances
}

// SettleUpPartners is who userID pays or is paid by in the reimbursements
// the Money tab suggests for a household with these balances: nobody when
// their balance is even.
func SettleUpPartners(aggregates []models.BalanceAggregate, userID uuid.UUID) []uuid.UUID {
	var partners []uuid.UUID
	for _, r := range suggestReimbursements(balancesFromAggregates(aggregates)) {
		switch userID {
		case r.FromUserID:
			partners = append(partners, r.ToUserID)
		case r.ToUserID:
			partners = append(partners, r.FromUserID)
		}
	}
	return partners
}

// OpenExpense is an expense someone is changing, read once with everything the
// change is checked against. Whoever opened it changes the Expense in it.
type OpenExpense struct {
	models.Expense
	was     models.Expense
	splits  []models.Split
	group   *models.Group
	members []models.GroupMembership
}

// OpenExpense reads an expense for a member of its household to change.
func (s *FinanceService) OpenExpense(ctx context.Context, userID, expenseID uuid.UUID) (*OpenExpense, error) {
	var open OpenExpense
	err := trip.Together(ctx,
		func(ctx context.Context) error {
			expense, splits, err := s.expenseAndSplits(ctx, expenseID)
			if err == nil {
				open.was, open.splits = *expense, splits
			}
			return err
		},
		func(ctx context.Context) (err error) {
			open.group, open.members, err = s.financeRepo.ExpenseHousehold(ctx, expenseID)
			return err
		})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if err := s.requireMember(ctx, open.was.GroupID, userID); err != nil {
		return nil, err
	}
	open.Expense = open.was
	return &open, nil
}

// UpdateExpense saves an opened expense and, when newSplits is not nil,
// replaces its splits with ones built from splitMode and newSplits on the new
// amount, under the rules of a new expense. With nil the splits stay, rescaled
// to a new amount. ErrExpenseChanged when someone else has written the expense
// since it was opened.
func (s *FinanceService) UpdateExpense(ctx context.Context, userID uuid.UUID, open *OpenExpense, splitMode string, newSplits []ExpenseSplitInput) error {
	version := open.UpdatedAt
	err := s.updateExpense(ctx, userID, open, splitMode, newSplits)
	if !mergedMeanwhile(err) {
		return err
	}
	again, err := s.OpenExpense(ctx, userID, open.ID)
	if err != nil {
		return err
	}
	again.Expense = open.Expense
	// The write stamps the expense before it is refused; the second try must
	// name the version the edit was made from.
	again.UpdatedAt = version
	err = s.updateExpense(ctx, userID, again, splitMode, newSplits)
	open.Expense = again.Expense
	return err
}

func (s *FinanceService) updateExpense(ctx context.Context, userID uuid.UUID, open *OpenExpense, splitMode string, newSplits []ExpenseSplitInput) error {
	// The expense answers with its splits, so the app's "you owe" line is
	// right as soon as the edit lands.
	expense, existing, splits := &open.Expense, &open.was, slices.Clone(open.splits)
	if expense.PayerID != existing.PayerID {
		if err := s.checkPayer(ctx, existing.GroupID, &expense.PayerID, open.members); err != nil {
			return err
		}
	}
	if err := checkAmount(expense.Amount); err != nil {
		return err
	}
	if err := normalizeBaseAmount(expense, open.group); err != nil {
		return err
	}

	if newSplits != nil {
		replaced, err := buildSplits(expense.BaseAmount, expense.PayerID, splitMode, newSplits)
		if err != nil {
			return err
		}
		if len(replaced) == 0 {
			return &api.ValidationError{Field: "splits", Message: "at least one split participant is required"}
		}
		if replaced, err = s.splitsOfMembers(ctx, existing.GroupID, expense.PayerID, replaced, open.members); err != nil {
			return err
		}
		edit := expenseEdit(existing, expense, userID)
		if !sameSplits(splits, replaced) {
			edit = withChange(edit, existing, expense, userID, "split")
		}
		if err := s.financeRepo.UpdateExpenseWithSplits(ctx, expense, replaced, edit); err != nil {
			return moneyWriteError(err)
		}
		expense.Splits = replaced
		s.publishFinanceEvent("expense:updated", existing.GroupID, expense.ID, "expense_id")
		return nil
	}

	edit := expenseEdit(existing, expense, userID)

	// Same amount and payer → splits already consistent, plain update is enough.
	if expense.BaseAmount == existing.BaseAmount && expense.PayerID == existing.PayerID {
		if err := s.financeRepo.UpdateExpense(ctx, expense, edit); err != nil {
			return moneyWriteError(err)
		}
		expense.Splits = splits
		s.publishFinanceEvent("expense:updated", existing.GroupID, expense.ID, "expense_id")
		return nil
	}

	// A new base_amount rescales the splits so their sum stays equal to it
	// (the invariant all balance math relies on). A new payer takes over the
	// settled split: the payer's own share is the settled one.
	if expense.BaseAmount != existing.BaseAmount {
		var err error
		if splits, err = rescaleSplits(splits, expense.BaseAmount); err != nil {
			return err
		}
	}
	if expense.PayerID != existing.PayerID {
		for i := range splits {
			switch splits[i].UserID {
			case existing.PayerID:
				splits[i].IsSettled = false
			case expense.PayerID:
				splits[i].IsSettled = true
			}
		}
	}
	if err := s.financeRepo.UpdateExpenseWithSplits(ctx, expense, splits, edit); err != nil {
		return moneyWriteError(err)
	}
	expense.Splits = splits
	s.publishFinanceEvent("expense:updated", existing.GroupID, expense.ID, "expense_id")
	return nil
}

// expenseEdit is what an update by editor changes, for the household feed
// (D-22), or nil when it changes nothing a person would notice.
func expenseEdit(before, after *models.Expense, editor uuid.UUID) *models.ExpenseEdit {
	var changed []string
	if before.Amount != after.Amount || before.Currency != after.Currency {
		changed = append(changed, "amount")
	}
	if before.Description != after.Description {
		changed = append(changed, "description")
	}
	if before.PayerID != after.PayerID {
		changed = append(changed, "payer")
	}
	if before.Date.UTC().Format(time.DateOnly) != after.Date.UTC().Format(time.DateOnly) {
		changed = append(changed, "date")
	}
	if before.Category != after.Category {
		changed = append(changed, "category")
	}
	if before.Notes != after.Notes {
		changed = append(changed, "notes")
	}
	if len(changed) == 0 {
		return nil
	}
	change := models.ExpenseChange{
		Changed:      changed,
		AmountBefore: before.Amount,
		AmountAfter:  after.Amount,
		Currency:     after.Currency,
	}
	if before.Currency != after.Currency {
		change.CurrencyBefore = before.Currency
	}
	return &models.ExpenseEdit{ExpenseID: after.ID, GroupID: before.GroupID, EditedBy: editor, ExpenseChange: change}
}

// sameSplits reports whether a and b charge the same people the same amounts.
func sameSplits(a, b []models.Split) bool {
	owed := map[uuid.UUID]int64{}
	for _, sp := range a {
		owed[sp.UserID] += sp.Amount
	}
	for _, sp := range b {
		owed[sp.UserID] -= sp.Amount
	}
	for _, v := range owed {
		if v != 0 {
			return false
		}
	}
	return true
}

// withChange adds what to the fields edit records as changed, making the
// edit when nothing else changed.
func withChange(edit *models.ExpenseEdit, before, after *models.Expense, editor uuid.UUID, what string) *models.ExpenseEdit {
	if edit == nil {
		return &models.ExpenseEdit{ExpenseID: after.ID, GroupID: before.GroupID, EditedBy: editor, ExpenseChange: models.ExpenseChange{
			Changed: []string{what}, AmountBefore: before.Amount, AmountAfter: after.Amount, Currency: after.Currency,
		}}
	}
	edit.Changed = append(edit.Changed, what)
	return edit
}

// rescaleSplits divides newTotal between the people the splits name, each in
// proportion to their split, the way buildSplits divides a new expense. The
// mode and weights a split was made with are not stored, so the current
// amounts stand in for them, except that splits no more than a cent apart are
// an equal split and divide like one: that keeps an equal split equal and
// makes a change of amount and back return the original splits. A split that
// owes nothing stays out. is_settled and user are preserved.
func rescaleSplits(splits []models.Split, newTotal int64) ([]models.Split, error) {
	out := make([]models.Split, 0, len(splits))
	for _, sp := range splits {
		if sp.Amount > 0 {
			out = append(out, sp)
		}
	}
	if len(out) == 0 {
		return out, nil
	}
	sort.Slice(out, func(i, j int) bool { return out[i].UserID.String() < out[j].UserID.String() })
	lo, hi := out[0].Amount, out[0].Amount
	for _, sp := range out {
		if sp.Amount < lo {
			lo = sp.Amount
		}
		if sp.Amount > hi {
			hi = sp.Amount
		}
	}
	weights := make([]int64, len(out))
	for i, sp := range out {
		weights[i] = sp.Amount
		if hi-lo <= 1 {
			weights[i] = 1
		}
	}
	for i, amount := range apportion(newTotal, weights) {
		if amount <= 0 {
			return nil, errTooSmallToSplit
		}
		out[i].Amount = amount
	}
	return out, nil
}

// DeleteExpense removes an expense, and with it the receipts no other
// expense, list item or note still shows. A member whose money is in it (its
// payer, or someone in its split) may, and so may whoever added it (D-82);
// the feed keeps the deletion (D-76).
func (s *FinanceService) DeleteExpense(ctx context.Context, userID, expenseID uuid.UUID) error {
	// The list lines it covered are free again once it is gone.
	groupID, freed, err := s.financeRepo.DeleteExpenseAhead(ctx, userID, expenseID)
	if err == nil {
		s.publishFinanceEvent("expense:deleted", groupID, expenseID, "expense_id")
		publishListItemsCharged(ctx, s.hub, groupID, freed...)
	}
	if !errors.Is(err, trip.ErrWaits) {
		return err
	}
	var existing *models.Expense
	err = trip.Together(ctx,
		func(ctx context.Context) (err error) {
			existing, err = s.financeRepo.GetExpenseByID(ctx, expenseID)
			return err
		},
		func(ctx context.Context) (err error) {
			if charger, ok := s.financeRepo.(listItemCharger); ok {
				if freed, err = charger.ListsChargedIn(ctx, expenseID); err != nil {
					log.Warn().Err(err).Str("expense_id", expenseID.String()).Msg("lists of a deleted expense")
				}
			}
			return nil
		})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireMember(ctx, existing.GroupID, userID); err != nil {
		return err
	}
	if existing.CreatedBy == nil || *existing.CreatedBy != userID {
		if err := s.requireInExpense(ctx, existing, userID); err != nil {
			return err
		}
	}
	receipts, err := s.financeRepo.DeleteExpense(ctx, expenseID, userID)
	if err != nil {
		return err
	}
	s.publishFinanceEvent("expense:deleted", existing.GroupID, expenseID, "expense_id")
	publishListItemsCharged(ctx, s.hub, existing.GroupID, freed...)
	if s.attachments != nil && len(receipts) > 0 {
		if err := s.attachments.DeleteOrphaned(ctx, existing.GroupID, receipts); err != nil {
			// The expense is gone; failing the request now would only make the
			// app retry a delete that 404s.
			log.Warn().Err(err).Str("expense_id", expenseID.String()).Msg("delete receipts of a deleted expense")
		}
	}
	return nil
}

// ------------------------------------------------------------------
// Splits
// ------------------------------------------------------------------

// GetSplit retrieves a split by ID.
func (s *FinanceService) GetSplit(ctx context.Context, userID uuid.UUID, splitID uuid.UUID) (*models.Split, error) {
	split, err := s.financeRepo.GetSplitByID(ctx, splitID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	expense, err := s.financeRepo.GetExpenseByID(ctx, split.ExpenseID)
	if err != nil {
		return nil, err
	}
	if err := s.requireMember(ctx, expense.GroupID, userID); err != nil {
		return nil, err
	}
	return split, nil
}

// CreateSplit adds a split to an expense. The payer's split is auto-settled.
// An expense's splits always add up to its amount, so a split is only
// accepted where the existing splits leave room for it.
func (s *FinanceService) CreateSplit(ctx context.Context, userID uuid.UUID, split *models.Split) error {
	expense, splits, err := s.splitsForWrite(ctx, userID, split.ExpenseID)
	if err != nil {
		return err
	}
	if err := s.checkSplit(ctx, expense, *split); err != nil {
		return err
	}
	if err := checkSplitSet(expense, append(splits, *split)); err != nil {
		return err
	}
	if split.UserID == expense.PayerID {
		split.IsSettled = true
	}
	if err := s.financeRepo.CreateSplit(ctx, split); err != nil {
		return shareWriteError(err)
	}
	s.publishFinanceEvent("expense:split_created", expense.GroupID, split.ID, "split_id")
	return nil
}

// UpdateSplit changes a split of expenseID: edit is given it as it is.
func (s *FinanceService) UpdateSplit(ctx context.Context, userID, expenseID, splitID uuid.UUID, edit func(*models.Split)) (*models.Split, error) {
	var existing *models.Split
	var expense *models.Expense
	var splits []models.Split
	var notWritable error
	read := func(ctx context.Context) (err error) {
		if existing, err = s.financeRepo.GetSplitByID(ctx, splitID); errors.Is(err, pgx.ErrNoRows) {
			return api.ErrNotFound
		}
		return err
	}
	write := func(ctx context.Context) error {
		expense, splits, notWritable = s.splitsForWrite(ctx, userID, expenseID)
		return nil
	}
	if err := trip.Together(ctx, read, write); err != nil {
		return nil, err
	}
	if existing.ExpenseID != expenseID {
		expense, splits, notWritable = s.splitsForWrite(ctx, userID, existing.ExpenseID)
	}
	if notWritable != nil {
		return nil, notWritable
	}
	split := *existing
	edit(&split)
	split.IsSettled = split.UserID == expense.PayerID
	if err := s.checkSplit(ctx, expense, split); err != nil {
		return nil, err
	}
	next := make([]models.Split, 0, len(splits))
	for _, sp := range splits {
		if sp.ID == split.ID {
			sp = split
		}
		next = append(next, sp)
	}
	if err := checkSplitSet(expense, next); err != nil {
		return nil, err
	}
	if err := s.financeRepo.UpdateSplit(ctx, &split); err != nil {
		return nil, shareWriteError(err)
	}
	s.publishFinanceEvent("expense:split_updated", expense.GroupID, split.ID, "split_id")
	return &split, nil
}

// DeleteSplit removes a split.
func (s *FinanceService) DeleteSplit(ctx context.Context, userID, splitID uuid.UUID) error {
	existing, err := s.financeRepo.GetSplitByID(ctx, splitID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return api.ErrNotFound
		}
		return err
	}
	expense, splits, err := s.splitsForWrite(ctx, userID, existing.ExpenseID)
	if err != nil {
		return err
	}
	next := make([]models.Split, 0, len(splits))
	for _, sp := range splits {
		if sp.ID != splitID {
			next = append(next, sp)
		}
	}
	if err := checkSplitSet(expense, next); err != nil {
		return err
	}
	if err := s.financeRepo.DeleteSplit(ctx, expense.ID, splitID); err != nil {
		return shareWriteError(err)
	}
	s.publishFinanceEvent("expense:split_deleted", expense.GroupID, splitID, "split_id")
	return nil
}

// splitsForWrite loads an expense and its splits for a caller about to change
// them: someone whose money is in it, its payer or someone in its split
// (D-82).
func (s *FinanceService) splitsForWrite(ctx context.Context, userID, expenseID uuid.UUID) (*models.Expense, []models.Split, error) {
	expense, splits, err := s.expenseAndSplits(ctx, expenseID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, nil, api.ErrNotFound
		}
		return nil, nil, err
	}
	if err := s.requireMember(ctx, expense.GroupID, userID); err != nil {
		return nil, nil, err
	}
	in := userID == expense.PayerID
	for _, sp := range splits {
		in = in || sp.UserID == userID
	}
	if !in {
		return nil, nil, &api.PermissionDeniedError{Message: "only the people in this expense can change its split"}
	}
	return expense, splits, nil
}

// checkSplit validates the split being written: a positive share owed by a
// member of the expense's household.
func (s *FinanceService) checkSplit(ctx context.Context, expense *models.Expense, split models.Split) error {
	if split.Amount <= 0 {
		return &api.ValidationError{Message: "split amount must be positive"}
	}
	if split.Amount > maxAmount {
		return errAmountTooLarge
	}
	if err := s.requireMember(ctx, expense.GroupID, split.UserID); err != nil {
		return refusal(err, &api.ValidationError{Message: "split user must be a member of this group"})
	}
	return nil
}

// checkSplitSet validates the splits an expense would have after a write:
// one per person, adding up to the expense's base amount.
func checkSplitSet(expense *models.Expense, splits []models.Split) error {
	seen := make(map[uuid.UUID]bool, len(splits))
	var sum int64
	for _, sp := range splits {
		if seen[sp.UserID] {
			return &api.ValidationError{Message: "this person already has a split on this expense"}
		}
		seen[sp.UserID] = true
		sum += sp.Amount
	}
	if sum != expense.BaseAmount {
		return &api.ValidationError{Message: "splits must add up to the expense amount"}
	}
	return nil
}

// ------------------------------------------------------------------
// Settlements
// ------------------------------------------------------------------

// CreateSettlement records a pending settlement. Only a participant (payer or
// receiver) may record it, and the counterparty must confirm it before it
// affects balances. The counterparty may be someone who has left the
// household, whose balance stays in it; see confirmsForFormerMember for who
// confirms then. The repository uses SELECT FOR UPDATE to prevent races.
//
// Someone who has left may record a payment of their own there too (D-82):
// they keep their money in the household.
func (s *FinanceService) CreateSettlement(ctx context.Context, userID uuid.UUID, settlement *models.Settlement) error {
	settlement.CreatedBy = userID
	var counterpartyLeft bool
	var unknown error
	if err := trip.Together(ctx, func(ctx context.Context) error {
		_, err := s.readAccess(ctx, settlement.GroupID, userID)
		return err
	}, func(ctx context.Context) error {
		counterpartyLeft, unknown = s.hasLeft(ctx, settlement.GroupID, settlement.Counterparty())
		return nil
	}); err != nil {
		return err
	}
	if err := checkAmount(settlement.Amount); err != nil {
		return err
	}
	if settlement.FromUserID == settlement.ToUserID {
		return &api.ValidationError{Message: "settlement must be between two different members"}
	}
	if userID != settlement.FromUserID && userID != settlement.ToUserID {
		return &api.ValidationError{Message: "only the payer or the receiver can record a settlement"}
	}
	if done, err := createOnce(ctx, "settlement", &settlement.ID, func(id uuid.UUID) error {
		made, err := s.financeRepo.GetSettlementByID(ctx, id)
		if err == nil {
			*settlement = *made
			s.publishSettlement("settlement:created", settlement.GroupID, settlement.ID)
		}
		return err
	}); done || err != nil {
		return err
	}
	if unknown != nil {
		return unknown
	}
	if counterpartyLeft {
		var err error
		if counterpartyLeft, err = s.followMerge(ctx, settlement); err != nil {
			return err
		}
	}
	settlement.Status = models.SettlementStatusPending
	if counterpartyLeft && s.confirmsForFormerMember(ctx, settlement, userID) {
		now := time.Now().UTC()
		settlement.Status = models.SettlementStatusConfirmed
		settlement.RespondedAt = &now
	}
	if err := s.financeRepo.CreateSettlement(ctx, settlement); err != nil {
		return moneyWriteError(err)
	}

	if s.dispatcher != nil && settlement.Status == models.SettlementStatusPending {
		s.tellOfPayment(ctx, *settlement, userID, counterpartyLeft)
	}
	s.publishSettlement("settlement:created", settlement.GroupID, settlement.ID)
	return nil
}

// tellOfPayment asks the other side of a new payment to confirm it.
func (s *FinanceService) tellOfPayment(ctx context.Context, made models.Settlement, userID uuid.UUID, counterpartyLeft bool) {
	tellAfter(ctx, userID, func(ctx context.Context) {
		settlement := &made
		creatorName := s.memberDisplayName(ctx, settlement.GroupID, settlement.CreatedBy)
		householdName, currency := s.householdNameAndCurrency(ctx, settlement.GroupID)
		amount := FormatMoney(settlement.Amount, currency, s.userLanguage(ctx, settlement.Counterparty()))
		var body string
		var template string
		if settlement.CreatedBy == settlement.FromUserID {
			body = creatorName + " says they paid you " + amount + " in " + householdName + ". Confirm to update balances."
			template = models.NotificationTemplateSettlementPaidYou
		} else {
			body = creatorName + " says you paid them " + amount + " in " + householdName + ". Confirm to update balances."
			template = models.NotificationTemplateSettlementYouPaid
		}
		payload := s.settlementPayload(settlement)
		payload.ActorID = settlement.CreatedBy
		payload.Copy = models.NewNotificationCopy(template,
			settlementCopyParams(creatorName, householdName, settlement.Amount, currency, amount))
		_ = s.dispatcher.DispatchToUsers(ctx, []uuid.UUID{settlement.Counterparty()}, settlement.GroupID,
			models.NotificationTypeSettlementRequested, "Settlement to confirm", body, payload)
		if counterpartyLeft {
			s.notifyInPlaceOfFormerMember(ctx, settlement)
		}
	})
}

// notifyInPlaceOfFormerMember tells the household's longest-standing member
// about a pending settlement whose counterparty has left: besides that
// person, who is told as anyone would be and may answer it themselves, they
// are the one who may confirm it (confirmsForFormerMember).
func (s *FinanceService) notifyInPlaceOfFormerMember(ctx context.Context, settlement *models.Settlement) {
	st, err := loadStanding(ctx, s.groupRepo, settlement.GroupID)
	if err != nil {
		return
	}
	first, ok := st.longestStanding()
	if !ok || !s.confirmsInPlace(settlement, first, st) || first == settlement.CreatedBy {
		return
	}
	fromName := s.memberDisplayName(ctx, settlement.GroupID, settlement.FromUserID)
	toName := s.memberDisplayName(ctx, settlement.GroupID, settlement.ToUserID)
	householdName, currency := s.householdNameAndCurrency(ctx, settlement.GroupID)
	for _, p := range []models.GroupMemberProfile{{UserID: first}} {
		amount := FormatMoney(settlement.Amount, currency, s.userLanguage(ctx, p.UserID))
		body := fromName + " says they paid " + toName + " " + amount + " in " + householdName + ". " +
			toName + " has left, so you can confirm it."
		payload := s.settlementPayload(settlement)
		payload.ActorID = settlement.CreatedBy
		params := settlementCopyParams(fromName, householdName, settlement.Amount, currency, amount)
		params["other_name"] = toName
		payload.Copy = models.NewNotificationCopy(models.NotificationTemplateSettlementMemberLeft, params)
		_ = s.dispatcher.DispatchToUsers(ctx, []uuid.UUID{p.UserID}, settlement.GroupID,
			models.NotificationTypeSettlementRequested, "Settlement to confirm", body, payload)
	}
}

// ListSettlements returns paginated settlements for a group.
// Someone who used to live there sees only their own (D-82).
func (s *FinanceService) ListSettlements(ctx context.Context, userID, groupID uuid.UUID, limit, offset int) ([]models.Settlement, error) {
	former, err := s.readAccess(ctx, groupID, userID)
	if err != nil {
		return nil, err
	}
	if former {
		return s.financeRepo.ListSettlementsInvolving(ctx, groupID, userID, limit, offset)
	}
	return s.financeRepo.ListSettlementsByGroup(ctx, groupID, limit, offset)
}

// RespondToSettlement lets the counterparty confirm or decline a pending
// settlement. Only the participant who did not record it may respond, also
// after they have left the household (D-82).
func (s *FinanceService) RespondToSettlement(ctx context.Context, userID, settlementID uuid.UUID, approve bool) (*models.Settlement, error) {
	settlement, err := s.financeRepo.GetSettlementByID(ctx, settlementID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if _, err := s.readAccess(ctx, settlement.GroupID, userID); err != nil {
		return nil, err
	}
	if userID != settlement.Counterparty() {
		counterpartyLeft, err := s.hasLeft(ctx, settlement.GroupID, settlement.Counterparty())
		if err != nil {
			return nil, err
		}
		if !counterpartyLeft || !s.confirmsForFormerMember(ctx, settlement, userID) {
			return nil, &api.PermissionDeniedError{}
		}
	}
	if settlement.Status != models.SettlementStatusPending {
		return nil, api.ErrConflict
	}

	status := models.SettlementStatusDeclined
	if approve {
		status = models.SettlementStatusConfirmed
	}
	now := time.Now().UTC()
	if err := s.financeRepo.UpdateSettlementStatus(ctx, settlementID, status, now); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// Lost a race with a concurrent response or cancellation.
			return nil, api.ErrConflict
		}
		return nil, err
	}
	settlement.Status = status
	settlement.RespondedAt = &now

	if s.dispatcher != nil && settlement.CreatedBy != userID {
		s.tellOfAnswer(ctx, *settlement, userID, approve)
	}
	s.publishSettlement("settlement:updated", settlement.GroupID, settlement.ID)
	return settlement, nil
}

// tellOfAnswer tells who recorded a payment what userID answered to it.
func (s *FinanceService) tellOfAnswer(ctx context.Context, answered models.Settlement, userID uuid.UUID, approve bool) {
	tellAfter(ctx, userID, func(ctx context.Context) {
		settlement := &answered
		// A recorder who has since moved out is not told: the household is not
		// theirs any more, as on creation.
		if s.requireMember(ctx, settlement.GroupID, settlement.CreatedBy) != nil {
			return
		}
		responderName := s.memberDisplayName(ctx, settlement.GroupID, userID)
		householdName, currency := s.householdNameAndCurrency(ctx, settlement.GroupID)
		amount := FormatMoney(settlement.Amount, currency, s.userLanguage(ctx, settlement.CreatedBy))
		nType, title, verb := models.NotificationTypeSettlementConfirmed, "Settlement confirmed", "confirmed"
		if !approve {
			nType, title, verb = models.NotificationTypeSettlementDeclined, "Settlement declined", "declined"
		}
		body := responderName + " " + verb + " your settlement of " + amount + " in " + householdName + "."
		payload := s.settlementPayload(settlement)
		payload.ActorID = userID
		template := models.NotificationTemplateSettlementConfirmed
		if !approve {
			template = models.NotificationTemplateSettlementDeclined
		}
		payload.Copy = models.NewNotificationCopy(template,
			settlementCopyParams(responderName, householdName, settlement.Amount, currency, amount))
		_ = s.dispatcher.DispatchToUsers(ctx, []uuid.UUID{settlement.CreatedBy}, settlement.GroupID,
			nType, title, body, payload)
	})
}

// DeleteSettlement removes a settlement. Only its two sides may (D-82): the
// creator cancels their own while it is pending (once the other person has
// answered, their cancel is a conflict and deletes nothing); the other side
// may take it away at any time, their confirmation with it. Either may have
// left the household since.
func (s *FinanceService) DeleteSettlement(ctx context.Context, userID, settlementID uuid.UUID) error {
	settlement, err := s.financeRepo.GetSettlementByID(ctx, settlementID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return api.ErrNotFound
		}
		return err
	}
	if _, err := s.readAccess(ctx, settlement.GroupID, userID); err != nil {
		return err
	}
	switch {
	case settlement.CreatedBy == userID:
		if settlement.Status != models.SettlementStatusPending {
			return api.ErrConflict
		}
	case userID == settlement.FromUserID || userID == settlement.ToUserID:
	default:
		return &api.PermissionDeniedError{Message: "only the two people in a payment can delete it"}
	}
	if err := s.financeRepo.DeleteSettlement(ctx, settlementID, settlement.Status); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// A response or another delete landed since the read above.
			return api.ErrConflict
		}
		return err
	}
	s.publishSettlement("settlement:deleted", settlement.GroupID, settlement.ID)
	return nil
}

// hasLeft reports whether userID is a former member of the household, and
// fails with a validation error for someone who never belonged to it: a
// settlement can only name people with a balance there.
func (s *FinanceService) hasLeft(ctx context.Context, groupID, userID uuid.UUID) (bool, error) {
	err := s.requireMember(ctx, groupID, userID)
	if err == nil {
		return false, nil
	}
	if !errors.Is(err, api.ErrPermissionDenied) {
		return false, err
	}
	profiles, err := s.groupRepo.ListMemberProfilesByGroup(ctx, groupID)
	if err != nil {
		return false, err
	}
	for _, p := range profiles {
		if p.UserID == userID && p.LeftAt != nil {
			return true, nil
		}
	}
	return false, &api.ValidationError{Message: "settlement must be between members of this household"}
}

// followMerge names, in a payment about to be recorded, the member its
// counterparty turned out to be ("That was me", D-83) in place of the guest: a
// phone that had not heard of the merge still sends the guest, whose part of
// the household is the member's now, and money put on the guest could never be
// settled. It reports whether the counterparty it leaves is a former member.
func (s *FinanceService) followMerge(ctx context.Context, settlement *models.Settlement) (left bool, err error) {
	profiles, err := s.groupRepo.ListMemberProfilesByGroup(ctx, settlement.GroupID)
	if err != nil {
		return false, err
	}
	who := followMerges(profiles, settlement.Counterparty())
	left = !slices.ContainsFunc(profiles, func(p models.GroupMemberProfile) bool {
		return p.UserID == who && p.LeftAt == nil
	})
	if who == settlement.CreatedBy {
		return false, &api.ValidationError{Message: "settlement must be between two different members"}
	}
	if settlement.CreatedBy == settlement.FromUserID {
		settlement.ToUserID = who
	} else {
		settlement.FromUserID = who
	}
	return left, nil
}

// confirmsForFormerMember reports whether userID may confirm a settlement in
// place of a counterparty who has left. The former member can answer it
// themselves (D-82); besides them, the receiver may (confirming only lowers
// what they are owed), and so may the household's longest-standing member,
// unless they are the one paying: nobody clears their own debt to someone who
// has gone.
func (s *FinanceService) confirmsForFormerMember(ctx context.Context, settlement *models.Settlement, userID uuid.UUID) bool {
	if userID == settlement.ToUserID {
		return true
	}
	st, err := loadStanding(ctx, s.groupRepo, settlement.GroupID)
	if err != nil {
		return false
	}
	return s.confirmsInPlace(settlement, userID, st)
}

// confirmsInPlace: userID is the longest-standing member and not the payer.
func (s *FinanceService) confirmsInPlace(settlement *models.Settlement, userID uuid.UUID, st standing) bool {
	first, ok := st.longestStanding()
	return ok && first == userID && userID != settlement.FromUserID
}

// settlementPayload builds the deep-link payload for settlement notifications.
func (s *FinanceService) settlementPayload(settlement *models.Settlement) models.NotificationPayload {
	return models.NotificationPayload{
		Screen:     models.ScreenSettlements,
		EntityType: models.EntityTypeSettlement,
		ID:         settlement.ID.String(),
		GroupID:    settlement.GroupID.String(),
	}
}

// memberDisplayName resolves a member's display name, falling back to
// "A group member" so notification bodies never show raw UUIDs.
func (s *FinanceService) memberDisplayName(ctx context.Context, groupID, userID uuid.UUID) string {
	profiles, err := s.groupRepo.ListMemberProfilesByGroup(ctx, groupID)
	if err == nil {
		for _, p := range profiles {
			if p.UserID == userID && strings.TrimSpace(p.DisplayName) != "" {
				return p.DisplayName
			}
		}
	}
	return "A group member"
}

func (s *FinanceService) householdName(ctx context.Context, groupID uuid.UUID) string {
	name, _ := s.householdNameAndCurrency(ctx, groupID)
	return name
}

// householdNameAndCurrency reads the household once for a notification:
// its name ("your household" when unknown) and its currency code (empty
// when unknown).
func (s *FinanceService) householdNameAndCurrency(ctx context.Context, groupID uuid.UUID) (name, currency string) {
	group, err := s.groupRepo.GetGroupByID(ctx, groupID)
	if err != nil {
		return "your household", ""
	}
	name = group.Name
	if strings.TrimSpace(name) == "" {
		name = "your household"
	}
	return name, group.Currency
}

// userLanguage is the app language a member last reported, empty when unknown
// (FormatMoney then writes English).
func (s *FinanceService) userLanguage(ctx context.Context, userID uuid.UUID) string {
	if s.users != nil {
		if user, err := s.users.GetByID(ctx, userID); err == nil && user.Language != nil {
			return *user.Language
		}
	}
	return ""
}

// settlementCopyParams are the notification copy params of a settlement: the
// amount as text in the recipient's language ("€20.00", "20,00 €") for older
// apps, and in minor units with its currency so an app writes it itself.
func settlementCopyParams(actorName, householdName string, amount int64, currency, amountText string) map[string]string {
	return map[string]string{
		"actor_name":   actorName,
		"amount":       amountText,
		"amount_minor": strconv.FormatInt(amount, 10),
		"currency":     currency,
		"group_name":   householdName,
	}
}

// publishSettlement emits an SSE event for a settlement state change.
func (s *FinanceService) publishSettlement(eventType string, groupID, settlementID uuid.UUID) {
	publishDomainEvent(s.hub, eventType, groupID, map[string]string{"settlement_id": settlementID.String()})
}

func (s *FinanceService) publishFinanceEvent(eventType string, groupID, id uuid.UUID, key string) {
	publishDomainEvent(s.hub, eventType, groupID, map[string]string{key: id.String()})
}

// ------------------------------------------------------------------
// Recurring Expenses
// ------------------------------------------------------------------

// CreateRecurringExpense creates a recurring expense.
func (s *FinanceService) CreateRecurringExpense(ctx context.Context, userID uuid.UUID, re *models.RecurringExpense) error {
	return orOnceMore(func() error { return s.createRecurringExpense(ctx, userID, re) })
}

func (s *FinanceService) createRecurringExpense(ctx context.Context, userID uuid.UUID, re *models.RecurringExpense) error {
	var group *models.Group
	var members []models.GroupMembership
	err := trip.Together(ctx,
		func(ctx context.Context) error { return s.requireMember(ctx, re.GroupID, userID) },
		func(ctx context.Context) error { return s.checkPayer(ctx, re.GroupID, &re.PayerID, nil) },
		func(ctx context.Context) error { return checkAmount(re.Amount) },
		func(ctx context.Context) (err error) {
			if len(re.SplitInputs) > 0 {
				members, err = s.groupRepo.ListMembershipsByGroup(ctx, re.GroupID)
			}
			return err
		},
		func(ctx context.Context) (err error) {
			group, err = s.groupRepo.GetGroupByID(ctx, re.GroupID)
			return err
		})
	if err != nil {
		return err
	}
	if err := s.validateRecurringSplitConfig(ctx, re, members, nil); err != nil {
		return err
	}
	if err := requireHouseholdCurrency(re, group); err != nil {
		return err
	}
	if err := checkAnchorDay(re, group.TimeZone); err != nil {
		return err
	}
	if done, err := createOnce(ctx, "recurring expense", &re.ID, func(id uuid.UUID) error {
		made, err := s.financeRepo.GetRecurringExpenseByID(ctx, id)
		if err == nil {
			*re = *made
			s.publishFinanceEvent("recurring_expense:created", re.GroupID, re.ID, "recurring_expense_id")
		}
		return err
	}); done || err != nil {
		return err
	}
	if err := s.financeRepo.CreateRecurringExpense(ctx, re); err != nil {
		return moneyWriteError(err)
	}
	s.publishFinanceEvent("recurring_expense:created", re.GroupID, re.ID, "recurring_expense_id")
	return nil
}

// checkAnchorDay accepts a rule's day of the month only where it differs
// from the first charge's own day because that month is too short: the first
// charge on the 30th of September keeping to the 31st. Any other day would
// move the rule off the day the person chose.
func checkAnchorDay(re *models.RecurringExpense, zone string) error {
	if re.AnchorDay == nil {
		return nil
	}
	first := re.NextDue.In(householdtime.Location(zone))
	lastOfMonth := time.Date(first.Year(), first.Month()+1, 0, 0, 0, 0, 0, time.UTC).Day()
	day := *re.AnchorDay
	if day == first.Day() {
		re.AnchorDay = nil
		return nil
	}
	if day < 1 || day > 31 || first.Day() != lastOfMonth || day < first.Day() {
		return &api.ValidationError{Field: "anchor_day", Message: "must be the first charge's day of the month, or a later one when that month is short"}
	}
	return nil
}

// GetRecurringExpense returns a recurring expense.
func (s *FinanceService) GetRecurringExpense(ctx context.Context, userID, id uuid.UUID) (*models.RecurringExpense, error) {
	re, err := s.financeRepo.GetRecurringExpenseByID(ctx, id)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if err := s.requireMember(ctx, re.GroupID, userID); err != nil {
		return nil, err
	}
	return re, nil
}

// ListRecurringExpenses returns paginated recurring expenses.
func (s *FinanceService) ListRecurringExpenses(ctx context.Context, userID, groupID uuid.UUID, limit, offset int) ([]models.RecurringExpense, error) {
	if err := s.requireMember(ctx, groupID, userID); err != nil {
		return nil, err
	}
	return s.financeRepo.ListRecurringExpenses(ctx, groupID, limit, offset)
}

// OpenRecurringExpense is a repeating expense someone is changing, as
// OpenExpense is an expense.
type OpenRecurringExpense struct {
	models.RecurringExpense
	was     models.RecurringExpense
	group   *models.Group
	members []models.GroupMembership
}

// OpenRecurringExpense reads a repeating expense for a member of its
// household to change.
func (s *FinanceService) OpenRecurringExpense(ctx context.Context, userID, id uuid.UUID) (*OpenRecurringExpense, error) {
	var open OpenRecurringExpense
	err := trip.Together(ctx,
		func(ctx context.Context) error {
			re, err := s.financeRepo.GetRecurringExpenseByID(ctx, id)
			if err == nil {
				open.was = *re
			}
			return err
		},
		func(ctx context.Context) (err error) {
			open.group, open.members, err = s.financeRepo.RecurringExpenseHousehold(ctx, id)
			return err
		})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, api.ErrNotFound
		}
		return nil, err
	}
	if err := s.requireMember(ctx, open.was.GroupID, userID); err != nil {
		return nil, err
	}
	open.RecurringExpense = open.was
	return &open, nil
}

// UpdateRecurringExpense saves an opened repeating expense.
func (s *FinanceService) UpdateRecurringExpense(ctx context.Context, userID uuid.UUID, open *OpenRecurringExpense) error {
	err := s.updateRecurringExpense(ctx, open)
	if !mergedMeanwhile(err) {
		return err
	}
	again, err := s.OpenRecurringExpense(ctx, userID, open.ID)
	if err != nil {
		return err
	}
	again.RecurringExpense = open.RecurringExpense
	again.Read = again.was.Read
	err = s.updateRecurringExpense(ctx, again)
	open.RecurringExpense = again.RecurringExpense
	return err
}

func (s *FinanceService) updateRecurringExpense(ctx context.Context, open *OpenRecurringExpense) error {
	re, existing := &open.RecurringExpense, &open.was
	if err := checkAmount(re.Amount); err != nil {
		return err
	}
	if re.PayerID != existing.PayerID {
		if err := s.checkPayer(ctx, existing.GroupID, &re.PayerID, open.members); err != nil {
			return err
		}
	} else if re.IsActive && !existing.IsActive {
		// The job pauses a rule whose payer has left and would pause it again
		// at its next due date. (The split's members are checked below.)
		if err := requireAmong(open.members, []uuid.UUID{re.PayerID}); err != nil {
			return &api.ValidationError{Message: "payer must be a member of this group"}
		}
	}
	re.GroupID = existing.GroupID
	// Someone already in the split who has since moved out may stay named:
	// the job leaves them out (D-62).
	named := make(map[uuid.UUID]bool, len(existing.SplitInputs))
	for _, si := range existing.SplitInputs {
		named[si.UserID] = true
	}
	if err := s.validateRecurringSplitConfig(ctx, re, open.members, named); err != nil {
		return err
	}
	if err := requireHouseholdCurrency(re, open.group); err != nil {
		return err
	}
	if err := s.financeRepo.UpdateRecurringExpense(ctx, re); err != nil {
		return moneyWriteError(err)
	}
	s.publishFinanceEvent("recurring_expense:updated", existing.GroupID, re.ID, "recurring_expense_id")
	return nil
}

// requireHouseholdCurrency keeps a recurring expense in its household's
// currency, filling it in when absent: the recurring job writes each
// expense at rate 1, which is right only in that currency.
func requireHouseholdCurrency(re *models.RecurringExpense, group *models.Group) error {
	if re.Currency == "" {
		re.Currency = group.Currency
	}
	if re.Currency != group.Currency {
		return &api.ValidationError{Field: "currency", Message: "a recurring expense is kept in the household currency (" + group.Currency + ")"}
	}
	return nil
}

// validateRecurringSplitConfig validates split_mode and split_inputs if a
// non-payer-only mode is set. Everyone named must live in the household,
// except the people in formerlyNamed (already in the rule's split).
func (s *FinanceService) validateRecurringSplitConfig(ctx context.Context, re *models.RecurringExpense, members []models.GroupMembership, formerlyNamed map[uuid.UUID]bool) error {
	if re.SplitMode == "" || re.SplitMode == "payer_only" {
		return nil
	}
	// Validate every referenced user is a group member, except those the
	// rule already named.
	splitUsers := make([]uuid.UUID, 0, len(re.SplitInputs))
	for _, si := range re.SplitInputs {
		if !formerlyNamed[si.UserID] {
			splitUsers = append(splitUsers, si.UserID)
		}
	}
	if err := requireAmong(members, splitUsers); err != nil {
		// A guest who is another member now: their place is that member's.
		for _, id := range splitUsers {
			now, named := memberNamed(ctx, s.groupRepo, re.GroupID, id)
			if errors.Is(named, api.ErrPermissionDenied) {
				return err
			}
			if named != nil {
				return named
			}
			if now != id {
				re.SplitInputs = repositories.MergeSplitInputs(re.SplitInputs, id, now)
			}
		}
	}
	// Validate the split math by attempting a dry-run build.
	inputs := toExpenseSplitInputs(re.SplitInputs)
	if _, err := buildSplits(re.Amount, re.PayerID, re.SplitMode, inputs); err != nil {
		return err
	}
	return nil
}

func toExpenseSplitInputs(in []models.RecurringSplitInput) []ExpenseSplitInput {
	out := make([]ExpenseSplitInput, len(in))
	for i, si := range in {
		out[i] = ExpenseSplitInput{
			UserID:     si.UserID,
			Amount:     si.Amount,
			Shares:     si.Shares,
			Percentage: si.Percentage,
		}
	}
	return out
}

// DeleteRecurringExpense removes a recurring expense. Anyone in it may
// (D-82): its payer, someone it names in its split, and, for one split among
// everyone living there, any member.
func (s *FinanceService) DeleteRecurringExpense(ctx context.Context, userID, id uuid.UUID) error {
	existing, err := s.financeRepo.GetRecurringExpenseByID(ctx, id)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.requireMember(ctx, existing.GroupID, userID); err != nil {
		return err
	}
	if !inRecurring(existing, userID) {
		return &api.PermissionDeniedError{Message: "only the people in this repeating expense can delete it"}
	}
	if err := s.financeRepo.DeleteRecurringExpense(ctx, id); err != nil {
		return err
	}
	s.publishFinanceEvent("recurring_expense:deleted", existing.GroupID, id, "recurring_expense_id")
	return nil
}

// inRecurring reports whether userID is in a repeating expense.
func inRecurring(re *models.RecurringExpense, userID uuid.UUID) bool {
	if re.PayerID == userID || re.SplitEveryone {
		return true
	}
	for _, si := range re.SplitInputs {
		if si.UserID == userID {
			return true
		}
	}
	return false
}

// ListExpenseSplits returns all splits for an expense.
func (s *FinanceService) ListExpenseSplits(ctx context.Context, userID, expenseID uuid.UUID) ([]models.Split, error) {
	expense, splits, err := s.expenseAndSplits(ctx, expenseID)
	if err != nil {
		return nil, err
	}
	former, err := s.readAccess(ctx, expense.GroupID, userID)
	if err != nil {
		return nil, err
	}
	if former {
		if err := s.requireInExpense(ctx, expense, userID); err != nil {
			return nil, err
		}
	}
	return splits, nil
}

// expenseAndSplits reads an expense and who shares it. Nobody has checked
// yet who may see it.
func (s *FinanceService) expenseAndSplits(ctx context.Context, expenseID uuid.UUID) (expense *models.Expense, splits []models.Split, err error) {
	err = trip.Together(ctx,
		func(ctx context.Context) (err error) {
			expense, err = s.financeRepo.GetExpenseByID(ctx, expenseID)
			return err
		},
		func(ctx context.Context) (err error) {
			splits, err = s.financeRepo.ListSplitsByExpense(ctx, expenseID)
			return err
		})
	return expense, splits, err
}

func calculateBalances(expenses []models.Expense, splits []models.Split, settlements []models.Settlement) []models.BalanceEntry {
	byUser := map[uuid.UUID]*models.BalanceEntry{}
	ensure := func(userID uuid.UUID) *models.BalanceEntry {
		if _, ok := byUser[userID]; !ok {
			byUser[userID] = &models.BalanceEntry{UserID: userID}
		}
		return byUser[userID]
	}

	for _, expense := range expenses {
		balance := ensure(expense.PayerID)
		balance.Paid += expense.BaseAmount
	}
	for _, split := range splits {
		balance := ensure(split.UserID)
		balance.Owed += split.Amount
	}
	for _, settlement := range settlements {
		if settlement.Status != models.SettlementStatusConfirmed {
			continue
		}
		from := ensure(settlement.FromUserID)
		to := ensure(settlement.ToUserID)
		from.Paid += settlement.Amount
		to.Owed += settlement.Amount
	}

	balances := make([]models.BalanceEntry, 0, len(byUser))
	for _, balance := range byUser {
		balance.Total = balance.Paid - balance.Owed
		balances = append(balances, *balance)
	}
	sort.Slice(balances, func(i, j int) bool {
		return balances[i].UserID.String() < balances[j].UserID.String()
	})
	return balances
}

func applyDisplayNames(balances []models.BalanceEntry, profiles []models.GroupMemberProfile) {
	names := map[uuid.UUID]string{}
	for _, profile := range profiles {
		names[profile.UserID] = profile.DisplayName
	}
	for i := range balances {
		if name := strings.TrimSpace(names[balances[i].UserID]); name != "" {
			balances[i].DisplayName = name
		} else {
			balances[i].DisplayName = balances[i].UserID.String()
		}
	}
}

func suggestReimbursements(balances []models.BalanceEntry) []models.ReimbursementSuggestion {
	working := make([]models.BalanceEntry, 0, len(balances))
	for _, balance := range balances {
		if balance.Total != 0 {
			working = append(working, balance)
		}
	}
	sort.Slice(working, func(i, j int) bool {
		left, right := working[i], working[j]
		if left.Total > 0 && right.Total < 0 {
			return true
		}
		if right.Total > 0 && left.Total < 0 {
			return false
		}
		return left.UserID.String() < right.UserID.String()
	})

	reimbursements := []models.ReimbursementSuggestion{}
	for len(working) > 1 {
		first := &working[0]
		last := &working[len(working)-1]
		if first.Total <= 0 || last.Total >= 0 {
			break
		}

		amount := first.Total
		if -last.Total < amount {
			amount = -last.Total
		}
		if amount > 0 {
			reimbursements = append(reimbursements, models.ReimbursementSuggestion{
				FromUserID:      last.UserID,
				FromDisplayName: last.DisplayName,
				ToUserID:        first.UserID,
				ToDisplayName:   first.DisplayName,
				Amount:          amount,
			})
		}

		first.Total -= amount
		last.Total += amount
		if last.Total == 0 {
			working = working[:len(working)-1]
		}
		if len(working) > 0 && working[0].Total == 0 {
			working = working[1:]
		}
	}
	return reimbursements
}

// errTooSmallToSplit refuses a split that would leave someone owing nothing:
// fewer cents than people, or a weight too small to earn a cent.
var errTooSmallToSplit = &api.ValidationError{Message: "the amount is too small to split between these people"}

func buildSplits(total int64, payerID uuid.UUID, splitMode string, inputs []ExpenseSplitInput) ([]models.Split, error) {
	if len(inputs) == 0 {
		return nil, nil
	}
	mode := strings.ToLower(strings.TrimSpace(splitMode))
	if mode == "" {
		mode = "equal"
	}

	sort.Slice(inputs, func(i, j int) bool {
		return inputs[i].UserID.String() < inputs[j].UserID.String()
	})
	seen := map[uuid.UUID]struct{}{}
	for _, input := range inputs {
		if input.UserID == uuid.Nil {
			return nil, &api.ValidationError{Message: "split user is required"}
		}
		if _, ok := seen[input.UserID]; ok {
			return nil, &api.ValidationError{Message: "duplicate split user"}
		}
		seen[input.UserID] = struct{}{}
	}

	amounts := make([]int64, len(inputs))
	switch mode {
	case "equal", "evenly":
		weights := make([]int64, len(inputs))
		for i := range weights {
			weights[i] = 1
		}
		amounts = apportion(total, weights)
	case "amount", "exact":
		var sum int64
		for i, input := range inputs {
			if input.Amount <= 0 {
				return nil, &api.ValidationError{Message: "split amounts must be positive"}
			}
			if input.Amount > maxAmount {
				return nil, errAmountTooLarge
			}
			amounts[i] = input.Amount
			sum += input.Amount
		}
		if sum != total {
			return nil, &api.ValidationError{Message: "split amounts must equal expense amount"}
		}
	case "shares":
		weights := make([]int64, len(inputs))
		for i, input := range inputs {
			if input.Shares <= 0 {
				return nil, &api.ValidationError{Message: "shares must be positive"}
			}
			weights[i] = input.Shares
		}
		amounts = apportion(total, weights)
	case "percentage":
		var percentageSum int64
		weights := make([]int64, len(inputs))
		for i, input := range inputs {
			if input.Percentage <= 0 {
				return nil, &api.ValidationError{Message: "percentages must be positive basis points"}
			}
			percentageSum += input.Percentage
			weights[i] = input.Percentage
		}
		if percentageSum != 10000 {
			return nil, &api.ValidationError{Message: "percentages must total 100% (basis points: 10000)"}
		}
		amounts = apportion(total, weights)
	default:
		return nil, &api.ValidationError{Message: "unsupported split mode"}
	}

	splits := make([]models.Split, 0, len(inputs))
	for i, input := range inputs {
		if amounts[i] <= 0 {
			return nil, errTooSmallToSplit
		}
		split := models.Split{UserID: input.UserID, Amount: amounts[i]}
		if input.UserID == payerID {
			split.IsSettled = true
		}
		splits = append(splits, split)
	}
	return splits, nil
}

// BuildExpenseSplits exposes split computation for jobs.
func BuildExpenseSplits(total int64, payerID uuid.UUID, splitMode string, inputs []ExpenseSplitInput) ([]models.Split, error) {
	return buildSplits(total, payerID, splitMode, inputs)
}

// apportion divides total in proportion to positive weights by largest
// remainder: each part is its exact share rounded down, then the cents left
// over go one each to the parts that rounding cut the most, the earlier part
// first on a tie. No part is a cent or more away from its exact share, and
// equal weights split like an equal split. The app mirrors this in
// FinanceRepository.localExpenseSplits (contracts/splits).
// The products and the sum of weights can pass int64, so they are big.Ints.
func apportion(total int64, weights []int64) []int64 {
	sum := new(big.Int)
	for _, w := range weights {
		sum.Add(sum, big.NewInt(w))
	}
	parts := make([]int64, len(weights))
	rems := make([]*big.Int, len(weights))
	left := total
	for i, w := range weights {
		part, rem := new(big.Int).QuoRem(new(big.Int).Mul(big.NewInt(total), big.NewInt(w)), sum, new(big.Int))
		parts[i], rems[i] = part.Int64(), rem
		left -= parts[i]
	}
	order := make([]int, len(weights))
	for i := range order {
		order[i] = i
	}
	sort.SliceStable(order, func(a, b int) bool { return rems[order[a]].Cmp(rems[order[b]]) > 0 })
	for _, i := range order[:left] {
		parts[i]++
	}
	return parts
}
