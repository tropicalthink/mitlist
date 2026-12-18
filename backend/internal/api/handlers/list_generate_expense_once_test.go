package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// Two housemates looking at the same list's cost summary on two phones both
// pressed "Generate expense": the shopping was charged twice. A second
// generate of the same priced items answers the expense already recorded.
func TestGenerateExpense_SameShoppingIsChargedOnce(t *testing.T) {
	clearTables(t)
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
	r.Post("/api/v1/lists", listHandler.CreateList)
	r.Post("/api/v1/lists/{id}/items", listHandler.CreateItem)
	r.Post("/api/v1/lists/{id}/generate-expense", listHandler.GenerateExpense)
	r.Get("/api/v1/expenses", financeHandler.ListExpenses)
	r.Delete("/api/v1/expenses/{id}", financeHandler.DeleteExpense)

	admin := createTestUser(t, "gen-once@example.com", "Password123!")
	mate := createTestUser(t, "gen-once-mate@example.com", "Password123!")
	adminTok, mateTok := generateTestToken(admin.ID), generateTestToken(mate.ID)
	group := &models.Group{ID: uuid.New(), Name: "Home", Currency: "EUR", CreatedBy: admin.ID,
		CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	ctx := context.Background()
	require.NoError(t, groupRepo.CreateGroup(ctx, group))
	require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{GroupID: group.ID, UserID: admin.ID, Role: "admin"}))
	require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{GroupID: group.ID, UserID: mate.ID, Role: "member"}))

	rec := execRequest(t, r, "POST", "/api/v1/lists", map[string]any{
		"group_id": group.ID.String(), "name": "Groceries", "type": "shopping",
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var list map[string]any
	parseJSONResponse(t, rec, &list)
	listID := list["id"].(string)
	addItem := func(price int) {
		rec := execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/items", map[string]any{
			"name": "Item", "quantity": 1, "unit": "pc", "price_cents": price,
		}, adminTok)
		requireStatus(t, rec, http.StatusCreated)
	}
	addItem(299)
	addItem(199)

	expenses := func() []map[string]any {
		rec := execRequest(t, r, "GET", "/api/v1/expenses?group_id="+group.ID.String(), nil, adminTok)
		requireStatus(t, rec, http.StatusOK)
		var out []map[string]any
		parseJSONResponse(t, rec, &out)
		return out
	}

	// Both phones at once.
	var wg sync.WaitGroup
	recs := make([]*httptest.ResponseRecorder, 2)
	for i, tok := range []string{adminTok, mateTok} {
		wg.Add(1)
		go func(i int, tok string) {
			defer wg.Done()
			req := buildRequest(t, "POST", "/api/v1/lists/"+listID+"/generate-expense", nil, tok)
			recs[i] = httptest.NewRecorder()
			r.ServeHTTP(recs[i], req)
		}(i, tok)
	}
	wg.Wait()
	require.Len(t, expenses(), 1, "the shopping is charged once")
	var first, second map[string]any
	parseJSONResponse(t, recs[0], &first)
	parseJSONResponse(t, recs[1], &second)
	require.Equal(t, first["id"], second["id"], "both phones are shown the one expense")
	statuses := []int{recs[0].Code, recs[1].Code}
	require.ElementsMatch(t, []int{http.StatusCreated, http.StatusOK}, statuses)

	// Later, once more: still the same expense.
	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", nil, mateTok)
	requireStatus(t, rec, http.StatusOK)
	require.Len(t, expenses(), 1)

	// Deleted by an admin, the shopping can be charged again.
	rec = execRequest(t, r, "DELETE", "/api/v1/expenses/"+first["id"].(string), nil, adminTok)
	require.Less(t, rec.Code, 300)
	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", nil, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	require.Len(t, expenses(), 1)

	// New shopping on the list is a new charge, of the new shopping only:
	// the items already in the first expense are not charged again.
	addItem(500)
	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", nil, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var third map[string]any
	parseJSONResponse(t, rec, &third)
	require.EqualValues(t, 500, third["amount"], "the items already charged were charged again")
	require.Len(t, expenses(), 2)

	// And again: nothing new, so the last expense is answered.
	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", nil, mateTok)
	requireStatus(t, rec, http.StatusOK)
	var again map[string]any
	parseJSONResponse(t, rec, &again)
	require.Equal(t, third["id"], again["id"])
	require.Len(t, expenses(), 2)

	// Deleting the first expense frees its items, and only them.
	var firstNow string
	for _, e := range expenses() {
		if e["id"] != third["id"] {
			firstNow = e["id"].(string)
		}
	}
	rec = execRequest(t, r, "DELETE", "/api/v1/expenses/"+firstNow, nil, adminTok)
	require.Less(t, rec.Code, 300)
	rec = execRequest(t, r, "POST", "/api/v1/lists/"+listID+"/generate-expense", nil, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var fourth map[string]any
	parseJSONResponse(t, rec, &fourth)
	require.EqualValues(t, 498, fourth["amount"])
	require.Len(t, expenses(), 2)
}
