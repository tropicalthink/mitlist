package handlers

import (
	"encoding/csv"
	"errors"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/recurringschedule"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// FinanceHandler exposes expense, split, settlement and recurring expense endpoints.
type FinanceHandler struct {
	service *services.FinanceService
}

// NewFinanceHandler creates a new FinanceHandler.
func NewFinanceHandler(service *services.FinanceService) *FinanceHandler {
	return &FinanceHandler{service: service}
}

// RegisterRoutes mounts all finance routes.
func (h *FinanceHandler) RegisterRoutes(r chi.Router) {
	r.Get("/finance/summary", h.GetFinanceSummary)
	r.Get("/finance/export/json", h.ExportExpensesJSON)
	r.Get("/finance/export/csv", h.ExportExpensesCSV)
	r.Get("/finance/settlements", h.ListSettlements)
	r.Get("/finance/former-households", h.ListFormerHouseholds)
	r.Post("/finance/settlements", middleware.Hasty(h.CreateGroupSettlement))
	r.Post("/finance/settlements/{id}/confirm", middleware.Hasty(h.ConfirmSettlement))
	r.Post("/finance/settlements/{id}/decline", middleware.Hasty(h.DeclineSettlement))
	r.Delete("/finance/settlements/{id}", middleware.Hasty(h.DeleteSettlement))
	r.Post("/expenses", middleware.Hasty(h.CreateExpense))
	r.Get("/expenses", h.ListExpenses)
	r.Get("/expenses/{id}", h.GetExpense)
	r.Patch("/expenses/{id}", middleware.Hasty(h.UpdateExpense))
	r.Delete("/expenses/{id}", middleware.Hasty(h.DeleteExpense))
	r.Post("/expenses/{id}/splits", middleware.Hasty(h.CreateSplit))
	r.Get("/expenses/{id}/splits", h.ListExpenseSplits)
	r.Patch("/expenses/{id}/splits/{split_id}", middleware.Hasty(h.UpdateSplit))
	r.Delete("/expenses/{id}/splits/{split_id}", middleware.Hasty(h.DeleteSplit))
	r.Post("/recurring-expenses", middleware.Hasty(h.CreateRecurringExpense))
	r.Get("/recurring-expenses", h.ListRecurringExpenses)
	r.Get("/recurring-expenses/{id}", h.GetRecurringExpense)
	r.Patch("/recurring-expenses/{id}", middleware.Hasty(h.UpdateRecurringExpense))
	r.Delete("/recurring-expenses/{id}", middleware.Hasty(h.DeleteRecurringExpense))
}

func (h *FinanceHandler) userID(r *http.Request) (uuid.UUID, bool) {
	user, ok := readerFromContext(r)
	if !ok {
		return uuid.Nil, false
	}
	return user.ID, true
}

// ------------------------------------------------------------------
// Expenses
// ------------------------------------------------------------------

// CreateExpense POST /api/v1/expenses
func (h *FinanceHandler) CreateExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		GroupID      uuid.UUID          `json:"group_id"`
		PayerID      uuid.UUID          `json:"payer_id"`
		Amount       int64              `json:"amount"`
		BaseAmount   int64              `json:"base_amount"`
		FxRate       float64            `json:"fx_rate"`
		Description  string             `json:"description"`
		Category     string             `json:"category"`
		Currency     string             `json:"currency"`
		Notes        string             `json:"notes"`
		Date         time.Time          `json:"date"`
		SplitUserIDs []uuid.UUID        `json:"split_user_ids"`
		SplitMode    string             `json:"split_mode"`
		Splits       []expenseSplitBody `json:"splits"`
		// ListItemIDs are the list lines the expense paid for (the shopping
		// trip's ticks, plans/072 thread 2); see FinanceService.ChargeListItems.
		ListItemIDs []uuid.UUID `json:"list_item_ids"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	expense := &models.Expense{
		GroupID:     req.GroupID,
		PayerID:     req.PayerID,
		Amount:      req.Amount,
		BaseAmount:  req.BaseAmount,
		FxRate:      req.FxRate,
		Description: req.Description,
		Category:    req.Category,
		Currency:    req.Currency,
		Notes:       req.Notes,
		Date:        req.Date,
	}
	splits := splitInputs(req.Splits)
	if len(splits) == 0 {
		for _, splitUserID := range req.SplitUserIDs {
			splits = append(splits, services.ExpenseSplitInput{UserID: splitUserID})
		}
	}
	if len(splits) == 0 {
		api.RespondError(w, &api.ValidationError{Message: "at least one split participant or split detail is required"})
		return
	}
	if err := h.service.CreateExpenseWithSplitMode(r.Context(), userID, expense, req.SplitMode, splits); err != nil {
		api.RespondError(w, err)
		return
	}
	// Best effort: the expense stands; only the lines' link would be missing.
	if err := h.service.ChargeListItems(r.Context(), expense, req.ListItemIDs); err != nil {
		log.Warn().Err(err).Str("expense_id", expense.ID.String()).Msg("charge list items")
	}
	api.RespondJSON(w, http.StatusCreated, expense)
}

// expenseSplitBody is one person's part of a split as the app sends it:
// the field the split mode reads (amount, shares or percentage in basis
// points), or none for an equal split.
type expenseSplitBody struct {
	UserID     uuid.UUID `json:"user_id"`
	Amount     int64     `json:"amount"`
	Shares     int64     `json:"shares"`
	Percentage int64     `json:"percentage"`
}

func splitInputs(body []expenseSplitBody) []services.ExpenseSplitInput {
	out := make([]services.ExpenseSplitInput, 0, len(body))
	for _, split := range body {
		out = append(out, services.ExpenseSplitInput{
			UserID:     split.UserID,
			Amount:     split.Amount,
			Shares:     split.Shares,
			Percentage: split.Percentage,
		})
	}
	return out
}

// ListExpenses GET /api/v1/expenses
func (h *FinanceHandler) ListExpenses(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	limit, offset := parsePagination(r)

	expenses, err := h.service.ListExpenses(r.Context(), userID, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	// Money reads this on every visit; most visits find nothing changed.
	respondJSONUnlessUnchanged(w, r, expenses)
}

// GetFinanceSummary GET /api/v1/finance/summary
func (h *FinanceHandler) GetFinanceSummary(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	summary, err := h.service.GetFinanceSummary(r.Context(), userID, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	respondJSONUnlessUnchanged(w, r, summary)
}

// GetExpense GET /api/v1/expenses/{id}
func (h *FinanceHandler) GetExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid expense id"})
		return
	}

	expense, err := h.service.GetExpense(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, expense)
}

// UpdateExpense PATCH /api/v1/expenses/{id}
func (h *FinanceHandler) UpdateExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid expense id"})
		return
	}

	var req struct {
		PayerID     *uuid.UUID `json:"payer_id,omitempty"`
		Amount      *int64     `json:"amount,omitempty"`
		Description *string    `json:"description,omitempty"`
		Category    *string    `json:"category,omitempty"`
		Currency    *string    `json:"currency,omitempty"`
		FxRate      *float64   `json:"fx_rate,omitempty"`
		// BaseAmount is accepted because the app sends the one it worked out,
		// but the server computes its own from amount and rate, as on create.
		BaseAmount *int64     `json:"base_amount,omitempty"`
		Notes      *string    `json:"notes,omitempty"`
		Date       *time.Time `json:"date,omitempty"`
		// ExpectedUpdatedAt enables optimistic concurrency: the client sends the
		// updated_at it based its edit on. If the server's row has moved on since
		// (another member edited it), we return 409 with the current expense
		// instead of silently clobbering their change. Mirrors the list-item
		// contract in list.go — an expense is the one entity where a silent
		// last-write-wins clobber costs somebody money.
		ExpectedUpdatedAt *time.Time `json:"expected_updated_at,omitempty"`
		// SplitMode and Splits, when sent, replace who shares the expense and
		// how, worked out like a new expense's. Without them the splits stay
		// (rescaled to a new amount).
		SplitMode string              `json:"split_mode,omitempty"`
		Splits    *[]expenseSplitBody `json:"splits,omitempty"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	existing, err := h.service.GetExpense(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	// Compared at second granularity: the client stores updated_at in Drift,
	// whose default DateTime storage is unix SECONDS, so the round-tripped base
	// loses sub-second precision. Truncating both sides avoids a false conflict
	// on every edit while still catching genuine concurrent ones.
	if req.ExpectedUpdatedAt != nil &&
		existing.UpdatedAt.Truncate(time.Second).
			After(req.ExpectedUpdatedAt.Truncate(time.Second)) {
		h.respondExpenseConflict(w, r, userID, existing)
		return
	}

	if req.PayerID != nil {
		existing.PayerID = *req.PayerID
	}
	if req.Amount != nil {
		existing.Amount = *req.Amount
	}
	if req.Description != nil {
		existing.Description = *req.Description
	}
	if req.Category != nil {
		existing.Category = *req.Category
	}
	if req.Currency != nil && *req.Currency != existing.Currency {
		existing.Currency = *req.Currency
		// The stored rate converted the old currency; a foreign one needs its own.
		existing.FxRate = 0
	}
	if req.FxRate != nil {
		existing.FxRate = *req.FxRate
	}
	if req.Notes != nil {
		existing.Notes = *req.Notes
	}
	if req.Date != nil {
		existing.Date = *req.Date
	}

	var newSplits []services.ExpenseSplitInput
	if req.Splits != nil {
		if len(*req.Splits) == 0 {
			api.RespondError(w, &api.ValidationError{Field: "splits", Message: "at least one split participant is required"})
			return
		}
		newSplits = splitInputs(*req.Splits)
	}

	if err := h.service.UpdateExpenseWithSplitMode(r.Context(), userID, existing, req.SplitMode, newSplits); err != nil {
		if !errors.Is(err, repositories.ErrExpenseChanged) {
			api.RespondError(w, err)
			return
		}
		// Someone else's edit landed while this one was being made.
		current, err := h.service.GetExpense(r.Context(), userID, id)
		if err != nil {
			api.RespondError(w, err)
			return
		}
		h.respondExpenseConflict(w, r, userID, current)
		return
	}
	api.RespondJSON(w, http.StatusOK, existing)
}

// respondExpenseConflict answers an edit made on an older version with the
// expense as it is now, its splits included: "use theirs" stores this answer,
// and a row without splits cannot say what the reader owes.
func (h *FinanceHandler) respondExpenseConflict(w http.ResponseWriter, r *http.Request, userID uuid.UUID, current *models.Expense) {
	splits, err := h.service.ListExpenseSplits(r.Context(), userID, current.ID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	withSplits := *current
	withSplits.Splits = splits
	api.RespondJSON(w, http.StatusConflict, map[string]any{
		"error":   "conflict",
		"message": "This expense was changed by someone else.",
		"current": withSplits,
	})
}

// ExportExpensesJSON GET /api/v1/finance/export/json
func (h *FinanceHandler) ExportExpensesJSON(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	expenses, err := h.service.ListAllExpenses(r.Context(), userID, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, expenses)
}

// ExportExpensesCSV GET /api/v1/finance/export/csv
func (h *FinanceHandler) ExportExpensesCSV(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	expenses, err := h.service.ExportExpenses(r.Context(), userID, groupID)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	w.Header().Set("Content-Type", "text/csv; charset=utf-8")
	w.Header().Set("Content-Disposition", `attachment; filename="expenses.csv"`)
	writer := csv.NewWriter(w)
	headers := []string{"date", "description", "category", "amount", "currency", "paid_by", "notes"}
	if err := writer.Write(headers); err != nil {
		api.RespondError(w, err)
		return
	}
	for _, expense := range expenses {
		row := []string{
			expense.Date,
			expense.Description,
			expense.Category,
			expense.Amount,
			expense.Currency,
			expense.PaidBy,
			expense.Notes,
		}
		sanitizeCSVRow(row)
		if err := writer.Write(row); err != nil {
			api.RespondError(w, err)
			return
		}
	}
	writer.Flush()
	if err := writer.Error(); err != nil {
		api.RespondError(w, err)
	}
}

func sanitizeCSVRow(row []string) {
	for i, s := range row {
		if len(s) > 0 && (s[0] == '=' || s[0] == '+' || s[0] == '-' || s[0] == '@') {
			row[i] = "'" + s
		}
	}
}

func isValidFrequency(freq string) bool {
	return recurringschedule.Valid(freq)
}

// DeleteExpense DELETE /api/v1/expenses/{id}
func (h *FinanceHandler) DeleteExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid expense id"})
		return
	}

	if err := h.service.DeleteExpense(r.Context(), userID, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ------------------------------------------------------------------
// Splits
// ------------------------------------------------------------------

// CreateSplit POST /api/v1/expenses/{id}/splits
func (h *FinanceHandler) CreateSplit(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	expenseID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid expense id"})
		return
	}

	var req struct {
		UserID uuid.UUID `json:"user_id"`
		Amount int64     `json:"amount"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	split := &models.Split{
		ExpenseID: expenseID,
		UserID:    req.UserID,
		Amount:    req.Amount,
	}
	if err := h.service.CreateSplit(r.Context(), userID, split); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, split)
}

// UpdateSplit PATCH /api/v1/expenses/{id}/splits/{split_id}
func (h *FinanceHandler) UpdateSplit(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	splitID, err := uuid.Parse(chi.URLParam(r, "split_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "split_id", Message: "invalid split id"})
		return
	}

	var req struct {
		UserID *uuid.UUID `json:"user_id,omitempty"`
		Amount *int64     `json:"amount,omitempty"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	expenseID, _ := uuid.Parse(chi.URLParam(r, "id")) // the split says which it is
	split, err := h.service.UpdateSplit(r.Context(), userID, expenseID, splitID, func(split *models.Split) {
		if req.UserID != nil {
			split.UserID = *req.UserID
		}
		if req.Amount != nil {
			split.Amount = *req.Amount
		}
	})
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, split)
}

// DeleteSplit DELETE /api/v1/expenses/{id}/splits/{split_id}
func (h *FinanceHandler) DeleteSplit(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	_, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid expense id"})
		return
	}
	splitID, err := uuid.Parse(chi.URLParam(r, "split_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "split_id", Message: "invalid split id"})
		return
	}

	if err := h.service.DeleteSplit(r.Context(), userID, splitID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ListExpenseSplits GET /api/v1/expenses/{id}/splits
func (h *FinanceHandler) ListExpenseSplits(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	expenseID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid expense id"})
		return
	}

	splits, err := h.service.ListExpenseSplits(r.Context(), userID, expenseID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, splits)
}

// ------------------------------------------------------------------
// Settlements
// ------------------------------------------------------------------

// CreateGroupSettlement POST /api/v1/finance/settlements
func (h *FinanceHandler) CreateGroupSettlement(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		GroupID    uuid.UUID `json:"group_id"`
		FromUserID uuid.UUID `json:"from_user_id"`
		ToUserID   uuid.UUID `json:"to_user_id"`
		Amount     int64     `json:"amount"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	settlement := &models.Settlement{
		GroupID:    req.GroupID,
		FromUserID: req.FromUserID,
		ToUserID:   req.ToUserID,
		Amount:     req.Amount,
	}
	if err := h.service.CreateSettlement(r.Context(), userID, settlement); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, settlement)
}

// ListSettlements GET /api/v1/finance/settlements?group_id=&limit=&offset=
func (h *FinanceHandler) ListSettlements(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid group id"})
		return
	}
	limit, offset := parsePagination(r)

	settlements, err := h.service.ListSettlements(r.Context(), userID, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	if settlements == nil {
		settlements = []models.Settlement{}
	}
	api.RespondJSON(w, http.StatusOK, settlements)
}

// ListFormerHouseholds GET /api/v1/finance/former-households: the
// households the caller used to live in and still has money in, each with
// the people they have money with there (D-82). The money routes answer them
// for those households, kept to their own expenses and payments.
func (h *FinanceHandler) ListFormerHouseholds(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	households, err := h.service.FormerHouseholds(r.Context(), userID)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, households)
}

// ConfirmSettlement POST /api/v1/finance/settlements/{id}/confirm
func (h *FinanceHandler) ConfirmSettlement(w http.ResponseWriter, r *http.Request) {
	h.respondToSettlement(w, r, true)
}

// DeclineSettlement POST /api/v1/finance/settlements/{id}/decline
func (h *FinanceHandler) DeclineSettlement(w http.ResponseWriter, r *http.Request) {
	h.respondToSettlement(w, r, false)
}

func (h *FinanceHandler) respondToSettlement(w http.ResponseWriter, r *http.Request, approve bool) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	settlementID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid settlement id"})
		return
	}

	settlement, err := h.service.RespondToSettlement(r.Context(), userID, settlementID, approve)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, settlement)
}

// DeleteSettlement DELETE /api/v1/finance/settlements/{id}
func (h *FinanceHandler) DeleteSettlement(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	settlementID, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid settlement id"})
		return
	}

	if err := h.service.DeleteSettlement(r.Context(), userID, settlementID); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ------------------------------------------------------------------
// Recurring Expenses
// ------------------------------------------------------------------

// CreateRecurringExpense POST /api/v1/recurring-expenses
func (h *FinanceHandler) CreateRecurringExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	var req struct {
		GroupID     uuid.UUID                    `json:"group_id"`
		PayerID     uuid.UUID                    `json:"payer_id"`
		Amount      int64                        `json:"amount"`
		Description string                       `json:"description"`
		Category    string                       `json:"category"`
		Currency    string                       `json:"currency"`
		Frequency   string                       `json:"frequency"`
		NextDue     time.Time                    `json:"next_due"`
		IsActive    bool                         `json:"is_active"`
		SplitMode   string                       `json:"split_mode"`
		SplitInputs []models.RecurringSplitInput `json:"split_inputs"`
		AnchorDay   *int                         `json:"anchor_day"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	if !isValidFrequency(req.Frequency) {
		api.RespondError(w, &api.ValidationError{Field: "frequency", Message: "must be one of: daily, weekly, biweekly, monthly, quarterly, yearly, or a cron expression that repeats at most once a day"})
		return
	}

	re := &models.RecurringExpense{
		GroupID:     req.GroupID,
		PayerID:     req.PayerID,
		Amount:      req.Amount,
		Description: req.Description,
		Category:    req.Category,
		Currency:    req.Currency,
		Frequency:   req.Frequency,
		NextDue:     req.NextDue,
		IsActive:    req.IsActive,
		SplitMode:   req.SplitMode,
		SplitInputs: req.SplitInputs,
		AnchorDay:   req.AnchorDay,
	}
	if err := h.service.CreateRecurringExpense(r.Context(), userID, re); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, re)
}

// ListRecurringExpenses GET /api/v1/recurring-expenses
func (h *FinanceHandler) ListRecurringExpenses(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID, err := uuid.Parse(r.URL.Query().Get("group_id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "valid group_id required"})
		return
	}

	limit, offset := parsePagination(r)

	expenses, err := h.service.ListRecurringExpenses(r.Context(), userID, groupID, limit, offset)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, expenses)
}

// GetRecurringExpense GET /api/v1/recurring-expenses/{id}
func (h *FinanceHandler) GetRecurringExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid recurring expense id"})
		return
	}

	re, err := h.service.GetRecurringExpense(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, re)
}

// UpdateRecurringExpense PATCH /api/v1/recurring-expenses/{id}
func (h *FinanceHandler) UpdateRecurringExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid recurring expense id"})
		return
	}

	var req struct {
		PayerID     *uuid.UUID                   `json:"payer_id,omitempty"`
		Amount      *int64                       `json:"amount,omitempty"`
		Description *string                      `json:"description,omitempty"`
		Category    *string                      `json:"category,omitempty"`
		Currency    *string                      `json:"currency,omitempty"`
		Frequency   *string                      `json:"frequency,omitempty"`
		NextDue     *time.Time                   `json:"next_due,omitempty"`
		IsActive    *bool                        `json:"is_active,omitempty"`
		SplitMode   *string                      `json:"split_mode,omitempty"`
		SplitInputs []models.RecurringSplitInput `json:"split_inputs,omitempty"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}

	existing, err := h.service.GetRecurringExpense(r.Context(), userID, id)
	if err != nil {
		api.RespondError(w, err)
		return
	}

	if req.PayerID != nil {
		existing.PayerID = *req.PayerID
	}
	if req.Amount != nil {
		existing.Amount = *req.Amount
	}
	if req.Description != nil {
		existing.Description = *req.Description
	}
	if req.Category != nil {
		existing.Category = *req.Category
	}
	if req.Currency != nil {
		existing.Currency = *req.Currency
	}
	if req.Frequency != nil {
		if !isValidFrequency(*req.Frequency) {
			api.RespondError(w, &api.ValidationError{Field: "frequency", Message: "must be one of: daily, weekly, biweekly, monthly, quarterly, yearly, or a cron expression that repeats at most once a day"})
			return
		}
		existing.Frequency = *req.Frequency
	}
	if req.NextDue != nil {
		existing.NextDue = *req.NextDue
	}
	if req.IsActive != nil {
		existing.IsActive = *req.IsActive
	}
	if req.SplitMode != nil {
		existing.SplitMode = *req.SplitMode
	}
	if req.SplitInputs != nil {
		existing.SplitInputs = req.SplitInputs
	}

	re := &models.RecurringExpense{
		ID:          id,
		PayerID:     existing.PayerID,
		Amount:      existing.Amount,
		Description: existing.Description,
		Category:    existing.Category,
		Currency:    existing.Currency,
		Frequency:   existing.Frequency,
		NextDue:     existing.NextDue,
		IsActive:    existing.IsActive,
		SplitMode:   existing.SplitMode,
		SplitInputs: existing.SplitInputs,
	}
	if err := h.service.UpdateRecurringExpense(r.Context(), userID, re); err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, re)
}

// DeleteRecurringExpense DELETE /api/v1/recurring-expenses/{id}
func (h *FinanceHandler) DeleteRecurringExpense(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.userID(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	id, err := uuid.Parse(chi.URLParam(r, "id"))
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "id", Message: "invalid recurring expense id"})
		return
	}

	if err := h.service.DeleteRecurringExpense(r.Context(), userID, id); err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
