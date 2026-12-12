package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// TestE2E_ListToExpenseFlow verifies the happy path: create list → add items with prices → cost summary → generate expense.
func TestE2E_ListToExpenseFlow(t *testing.T) {
	clearTables(t)

	// Setup repos and services shared across handlers
	listRepo := newTestListRepo()
	groupRepo := newTestGroupRepo()
	financeRepo := newTestFinanceRepo()

	listSvc := services.NewListService(listRepo, groupRepo)
	financeSvc := services.NewFinanceService(financeRepo, groupRepo)
	listSvc.SetExpenses(financeSvc)

	listHandler := NewListHandler(listSvc, nil)
	financeHandler := NewFinanceHandler(financeSvc)

	r := chi.NewRouter()
	r.Use(testAuthMiddleware)

	// List routes
	r.Post("/api/v1/lists", listHandler.CreateList)
	r.Get("/api/v1/lists", listHandler.ListLists)
	r.Get("/api/v1/lists/{id}", listHandler.GetList)
	r.Post("/api/v1/lists/{id}/items", listHandler.CreateItem)
	r.Get("/api/v1/lists/{id}/cost-summary", listHandler.GetCostSummary)
	r.Post("/api/v1/lists/{id}/generate-expense", listHandler.GenerateExpense)

	// Finance routes
	r.Post("/api/v1/expenses", financeHandler.CreateExpense)
	r.Get("/api/v1/expenses", financeHandler.ListExpenses)

	// Create user and group
	user := createTestUser(t, "e2e@example.com", "Password123!")
	token := generateTestToken(user.ID)

	group := &models.Group{
		ID:        uuid.New(),
		Name:      "E2E Household",
		Currency:  "EUR",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	require.NoError(t, groupRepo.CreateMembership(context.Background(), &models.GroupMembership{
		GroupID: group.ID,
		UserID:  user.ID,
		Role:    "admin",
	}))
	housemate := createTestUser(t, "e2e-housemate@example.com", "Password123!")
	require.NoError(t, groupRepo.CreateMembership(context.Background(), &models.GroupMembership{
		GroupID: group.ID,
		UserID:  housemate.ID,
		Role:    "member",
	}))

	// 1. Create a shopping list
	rec := execRequest(t, r, "POST", "/api/v1/lists", map[string]any{
		"group_id": group.ID.String(),
		"name":     "Groceries",
		"type":     "shopping",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var listResp map[string]any
	parseJSONResponse(t, rec, &listResp)
	listID := listResp["id"].(string)

	// 2. Add items with prices
	items := []struct {
		name       string
		priceCents int
	}{
		{"Milk", 299},
		{"Bread", 199},
		{"Eggs", 349},
	}
	for _, item := range items {
		rec := execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/items", map[string]any{
			"name":        item.name,
			"quantity":    1,
			"unit":        "pc",
			"price_cents": item.priceCents,
		}, token)
		requireStatus(t, rec, http.StatusCreated)
	}

	// 3. Get cost summary
	rec = execRequest(t, r, "GET", "/api/v1/lists/"+listID+"/cost-summary", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var summaryResp map[string]any
	parseJSONResponse(t, rec, &summaryResp)
	assert.Equal(t, float64(847), summaryResp["total_cents"])
	// Two members: each owes half, rounded up.
	assert.Equal(t, float64(424), summaryResp["equal_share_cents"])

	// 4. Generate expense from list
	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", map[string]any{
		"description": "Groceries shopping",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var expenseResp map[string]any
	parseJSONResponse(t, rec, &expenseResp)
	assert.Equal(t, "Groceries shopping", expenseResp["description"])
	assert.Equal(t, float64(847), expenseResp["amount"])

	// 5. The expense is recorded: in the household's currency, split equally
	// between the members, so the shopping is charged to someone.
	rec = execRequest(t, r, "GET", "/api/v1/expenses?group_id="+group.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var expenses []map[string]any
	parseJSONResponse(t, rec, &expenses)
	require.Len(t, expenses, 1)
	assert.Equal(t, "Groceries shopping", expenses[0]["description"])
	assert.Equal(t, float64(847), expenses[0]["amount"])
	assert.Equal(t, "EUR", expenses[0]["currency"])
	splits, _ := expenses[0]["splits"].([]any)
	assert.Len(t, splits, 2)
}

// A list's priced items whose adders' accounts are gone (list_items.added_by
// is ON DELETE SET NULL) still add up: Generate expense records their total.
// Before, it answered 400 "list has no priced items" while the list showed
// the total.
func TestE2E_ListToExpense_ItemsWhoseAddersAreGone(t *testing.T) {
	clearTables(t)
	listRepo := newTestListRepo()
	groupRepo := newTestGroupRepo()
	financeRepo := newTestFinanceRepo()
	listSvc := services.NewListService(listRepo, groupRepo)
	financeSvc := services.NewFinanceService(financeRepo, groupRepo)
	listSvc.SetExpenses(financeSvc)
	listHandler := NewListHandler(listSvc, nil)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Post("/api/v1/lists", listHandler.CreateList)
	r.Post("/api/v1/lists/{id}/items", listHandler.CreateItem)
	r.Post("/api/v1/lists/{id}/generate-expense", listHandler.GenerateExpense)

	user := createTestUser(t, "e2e-gone@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "Gone Household", Currency: "EUR", CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	require.NoError(t, groupRepo.CreateMembership(context.Background(), &models.GroupMembership{
		GroupID: group.ID, UserID: user.ID, Role: "admin",
	}))

	rec := execRequest(t, r, "POST", "/api/v1/lists", map[string]any{
		"group_id": group.ID.String(), "name": "Groceries", "type": "shopping",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var list map[string]any
	parseJSONResponse(t, rec, &list)
	listID := list["id"].(string)
	for _, price := range []int{299, 199} {
		rec := execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/items", map[string]any{
			"name": "Item", "quantity": 1, "unit": "pc", "price_cents": price,
		}, token)
		requireStatus(t, rec, http.StatusCreated)
	}
	_, err := testDB.Exec(context.Background(), `UPDATE list_items SET added_by = NULL WHERE list_id = $1`, listID)
	require.NoError(t, err)

	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", map[string]any{
		"description": "Groceries shopping",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var expense map[string]any
	parseJSONResponse(t, rec, &expense)
	assert.Equal(t, float64(498), expense["amount"])
}
