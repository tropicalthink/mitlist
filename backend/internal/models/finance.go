package models

import (
	"time"

	"github.com/google/uuid"
)

// Expense represents a group expense.
type Expense struct {
	ID          uuid.UUID `json:"id"`
	GroupID     uuid.UUID `json:"group_id"`
	PayerID     uuid.UUID `json:"payer_id"`
	Amount      int64     `json:"amount"`
	BaseAmount  int64     `json:"base_amount"`
	FxRate      float64   `json:"fx_rate"`
	Description string    `json:"description"`
	Category    string    `json:"category"`
	Currency    string    `json:"currency"`
	Notes       string    `json:"notes"`
	Date        time.Time `json:"date"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
	// BaseCurrency is the household currency BaseAmount was worked out in,
	// as read when the expense was made. Not stored: the insert checks the
	// household still counts in it.
	BaseCurrency string `json:"-" db:"-"`
	// Splits are sent with the expense list and an edit's 409, so the app can say what
	// each expense means for the reader ("you owe €12") with the balance's
	// own math, without a request per row.
	Splits []Split `json:"splits,omitempty" db:"-"`
	// CreatedBy is who added the expense when it was not its payer (D-82:
	// they may delete it too); nil otherwise and for older expenses. Sent so
	// the app can offer them Delete; an older server sends none.
	CreatedBy *uuid.UUID `json:"created_by,omitempty" db:"created_by"`
}

// Split represents an expense split among users.
type Split struct {
	ID        uuid.UUID `json:"id"`
	ExpenseID uuid.UUID `json:"expense_id"`
	UserID    uuid.UUID `json:"user_id"`
	Amount    int64     `json:"amount"`
	IsSettled bool      `json:"is_settled"`
	CreatedAt time.Time `json:"created_at"`
}

// SettlementStatus is the approval state of a settlement. Only confirmed
// settlements count toward balances.
type SettlementStatus string

const (
	SettlementStatusPending   SettlementStatus = "pending"
	SettlementStatusConfirmed SettlementStatus = "confirmed"
	SettlementStatusDeclined  SettlementStatus = "declined"
)

// Settlement represents a payment between two users. It is recorded by one
// participant (CreatedBy) and must be confirmed by the other before it affects
// balances.
type Settlement struct {
	ID          uuid.UUID        `json:"id"`
	GroupID     uuid.UUID        `json:"group_id"`
	FromUserID  uuid.UUID        `json:"from_user_id"`
	ToUserID    uuid.UUID        `json:"to_user_id"`
	Amount      int64            `json:"amount"`
	Status      SettlementStatus `json:"status"`
	CreatedBy   uuid.UUID        `json:"created_by"`
	RespondedAt *time.Time       `json:"responded_at,omitempty"`
	CreatedAt   time.Time        `json:"created_at"`
}

// Counterparty returns the participant who must approve the settlement — the
// one who did not record it.
func (s *Settlement) Counterparty() uuid.UUID {
	if s.CreatedBy == s.FromUserID {
		return s.ToUserID
	}
	return s.FromUserID
}

// BalanceEntry summarizes how much a user has paid, owes, and is net owed.
type BalanceEntry struct {
	UserID      uuid.UUID `json:"user_id"`
	DisplayName string    `json:"display_name"`
	Paid        int64     `json:"paid"`
	Owed        int64     `json:"owed"`
	Total       int64     `json:"total"`
}

// ReimbursementSuggestion is the minimal payment needed to simplify balances.
type ReimbursementSuggestion struct {
	FromUserID      uuid.UUID `json:"from_user_id"`
	FromDisplayName string    `json:"from_display_name"`
	ToUserID        uuid.UUID `json:"to_user_id"`
	ToDisplayName   string    `json:"to_display_name"`
	Amount          int64     `json:"amount"`
}

// FinanceSummary is the canonical server-side projection for group balances.
type FinanceSummary struct {
	Balances       []BalanceEntry            `json:"balances"`
	Reimbursements []ReimbursementSuggestion `json:"reimbursements"`
}

// RecurringSplitInput describes one participant's share for a recurring expense.
type RecurringSplitInput struct {
	UserID     uuid.UUID `json:"user_id"`
	Amount     int64     `json:"amount"`
	Shares     int64     `json:"shares"`
	Percentage int64     `json:"percentage"`
}

// BalanceAggregate is the raw per-user aggregate returned by the database for
// the GetGroupBalanceAggregates query. It carries the four raw sums that the
// in-memory calculateBalances helper previously assembled from three full
// table scans. The mapping to BalanceEntry is:
//
//	Paid  = ExpensePaid  + SettledOut  (payer credits + settlement debits from)
//	Owed  = SplitOwed   + SettledIn   (split debits  + settlement credits to)
//	Total = Paid - Owed
type BalanceAggregate struct {
	UserID      uuid.UUID
	ExpensePaid int64 // SUM(expenses.base_amount) WHERE payer_id = user_id
	SplitOwed   int64 // SUM(splits.amount) — IsSettled is ignored
	SettledOut  int64 // SUM(settlements.amount) WHERE from_user_id = user_id
	SettledIn   int64 // SUM(settlements.amount) WHERE to_user_id = user_id
}

// RecurringExpense represents a repeating expense.
type RecurringExpense struct {
	ID          uuid.UUID             `json:"id"`
	GroupID     uuid.UUID             `json:"group_id"`
	PayerID     uuid.UUID             `json:"payer_id"`
	Amount      int64                 `json:"amount"`
	Description string                `json:"description"`
	Category    string                `json:"category"`
	Currency    string                `json:"currency"`
	Frequency   string                `json:"frequency"`
	NextDue     time.Time             `json:"next_due"`
	IsActive    bool                  `json:"is_active"`
	CreatedAt   time.Time             `json:"created_at"`
	SplitMode   string                `json:"split_mode"`
	SplitInputs []RecurringSplitInput `json:"split_inputs"`
	// SplitEveryone: the rule is split equally among everyone living in the
	// household when it runs (D-62), not among the people it names. The
	// server sets it: true when an equal split named everyone living there
	// as it was saved.
	SplitEveryone bool `json:"split_everyone"`
	// AnchorDay is the day of the month a monthly, quarterly or yearly rule
	// keeps to when its first charge falls on a short month's last day
	// ("Make it repeat" on the 31st: first charge the 30th, then the 31st
	// again). Set on create only; empty, the first charge's day.
	AnchorDay *int `json:"anchor_day,omitempty"`
	// Read is the rule's schedule as it was read, for an edit made from it;
	// nil when nobody read it.
	Read *RecurringSchedule `json:"-"`
}

// RecurringSchedule is when a repeating expense is next charged, and what
// that is worked out from.
type RecurringSchedule struct {
	NextDue   time.Time
	AnchorDay *int
	IsActive  bool
	TimeZone  string // the household's
}

// ExpenseCategory groups expenses by category.
type ExpenseCategory struct {
	ID      uuid.UUID `json:"id"`
	GroupID uuid.UUID `json:"group_id"`
	Name    string    `json:"name"`
	Color   string    `json:"color"`
}

// SettlementMethod is a way to settle debts.
type SettlementMethod struct {
	ID   uuid.UUID `json:"id"`
	Name string    `json:"name"`
}

// PaymentMethod is a way to pay for expenses.
type PaymentMethod struct {
	ID   uuid.UUID `json:"id"`
	Name string    `json:"name"`
}
