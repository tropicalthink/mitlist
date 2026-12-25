package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// scopeWorld is one person who belongs to two households, A and B, with
// something of B's in every route family a credential can reach.
type scopeWorld struct {
	user         *models.User
	a, b         *models.Group
	listA, listB *models.List
	itemB        *models.ListItem
	expenseB     *models.Expense
	mealPlanB    *models.MealPlan
	router       chi.Router
	credentials  *services.IntegrationCredentialService
	sessionToken string
	headerA      map[string]string
}

// newScopeWorld mounts the real credential middleware in front of the list,
// finance, group, activity, meal plan and event stream routes.
func newScopeWorld(t *testing.T) *scopeWorld {
	t.Helper()
	clearTables(t)
	ctx := context.Background()
	_, _ = testDB.Exec(ctx, "DELETE FROM integration_credentials")
	t.Cleanup(func() { _, _ = testDB.Exec(context.Background(), "DELETE FROM integration_credentials") })

	groupRepo, listRepo, recipeRepo := newTestGroupRepo(), newTestListRepo(), newTestRecipeRepo()
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), newTestMailService())
	credentials := services.NewIntegrationCredentialService(repositories.NewIntegrationCredentialRepository(testDB), groupRepo)

	r := chi.NewRouter()
	r.Route("/api/v1", func(r chi.Router) {
		NewSSEHandler(sse.New(), testJWT, userSvc, groupRepo, credentials).RegisterRoutes(r)
		r.Group(func(r chi.Router) {
			r.Use(middleware.AuthWithCredentials(testJWT, userSvc, credentials))
			NewGroupHandler(services.NewGroupService(groupRepo, newTestUserRepo())).RegisterRoutes(r)
			NewListHandler(services.NewListService(listRepo, groupRepo), nil).RegisterRoutes(r)
			NewFinanceHandler(services.NewFinanceService(newTestFinanceRepo(), groupRepo)).RegisterRoutes(r)
			NewWeeklySummaryHandler(services.NewWeeklySummaryService(repositories.NewWeeklySummaryRepository(testDB), groupRepo)).RegisterRoutes(r)
			NewActivityHandler(services.NewActivityService(newTestActivityRepo(), groupRepo)).RegisterRoutes(r)
			NewMealPlanHandler(services.NewMealPlanService(repositories.NewMealPlanRepo(testDB), groupRepo, recipeRepo, listRepo)).RegisterRoutes(r)
		})
	})

	w := &scopeWorld{router: r, credentials: credentials}
	w.user = createTestUser(t, "two-homes@example.com", "Password123!")
	w.sessionToken = generateTestToken(w.user.ID)
	now := time.Now().UTC()
	w.a = &models.Group{ID: uuid.New(), Name: "A", CreatedBy: w.user.ID, Currency: "USD"}
	w.b = &models.Group{ID: uuid.New(), Name: "B", CreatedBy: w.user.ID, Currency: "USD"}
	require.NoError(t, groupRepo.CreateGroup(ctx, w.a))
	require.NoError(t, groupRepo.CreateGroup(ctx, w.b))
	addTestMembership(t, w.a.ID, w.user.ID, "admin")
	addTestMembership(t, w.b.ID, w.user.ID, "admin")
	w.headerA = map[string]string{"X-Mitlist-Group-ID": w.a.ID.String()}

	w.listA = &models.List{ID: uuid.New(), GroupID: w.a.ID, Name: "A groceries", Type: "shopping", CreatedAt: now, UpdatedAt: now}
	w.listB = &models.List{ID: uuid.New(), GroupID: w.b.ID, Name: "B secret list", Type: "shopping", CreatedAt: now, UpdatedAt: now}
	require.NoError(t, listRepo.CreateList(ctx, w.listA))
	require.NoError(t, listRepo.CreateList(ctx, w.listB))
	w.itemB = &models.ListItem{ID: uuid.New(), ListID: w.listB.ID, Name: "B item", Quantity: 1, AddedBy: &w.user.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, listRepo.CreateItem(ctx, w.itemB))
	w.expenseB = &models.Expense{ID: uuid.New(), GroupID: w.b.ID, PayerID: w.user.ID, Amount: 4200, BaseAmount: 4200, FxRate: 1,
		Description: "B rent", Category: "rent", Currency: "USD", Date: now, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestFinanceRepo().CreateExpense(ctx, w.expenseB))
	recipeB := &models.Recipe{UserID: w.user.ID, Title: "B curry", Visibility: models.RecipeVisibilityHousehold, GroupID: &w.b.ID}
	require.NoError(t, recipeRepo.CreateRecipe(ctx, recipeB))
	w.mealPlanB = &models.MealPlan{GroupID: w.b.ID, Date: now, Slot: "dinner", RecipeID: &recipeB.ID, Servings: 2}
	require.NoError(t, repositories.NewMealPlanRepo(testDB).CreateMealPlan(ctx, w.mealPlanB))
	return w
}

// do sends one request with a short deadline, so an event stream that
// opens instead of being refused ends and reports its status.
func (w *scopeWorld) do(t *testing.T, method, path, body, token string, headers map[string]string) *httptest.ResponseRecorder {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 300*time.Millisecond)
	defer cancel()
	req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	w.router.ServeHTTP(rec, req)
	return rec
}

// A credential scoped to household A reaches nothing of household B, though
// its owner belongs to both, whatever household the request names in the
// header, the query, the path or the body.
func TestCredentialScope_OtherHouseholdOutOfReach(t *testing.T) {
	w := newScopeWorld(t)
	_, token, err := w.credentials.Create(context.Background(), w.user.ID, services.CreateIntegrationCredentialInput{
		Name: "home assistant for A", GroupIDs: []uuid.UUID{w.a.ID}, Scopes: []string{"write"},
	})
	require.NoError(t, err)
	b := w.b.ID.String()

	rec := w.do(t, http.MethodGet, "/api/v1/groups", "", token, nil)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var listed []models.Group
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 1)
	require.Equal(t, w.a.ID, listed[0].ID)

	rec = w.do(t, http.MethodPost, "/api/v1/shopping/complete", `{"item_ids":["`+w.itemB.ID.String()+`"]}`, token, w.headerA)
	assert.JSONEq(t, `{"completed":0}`, rec.Body.String(), "bulk check-off reached B's item")

	for _, c := range []struct{ name, method, path, body string }{
		{"list items", http.MethodGet, "/api/v1/lists/" + w.listB.ID.String() + "/items", ""},
		{"delete list", http.MethodDelete, "/api/v1/lists/" + w.listB.ID.String(), ""},
		{"expense", http.MethodGet, "/api/v1/expenses/" + w.expenseB.ID.String(), ""},
		{"household", http.MethodGet, "/api/v1/groups/" + b, ""},
		{"weekly summary", http.MethodGet, "/api/v1/groups/" + b + "/weekly-summary", ""},
		{"activity", http.MethodGet, "/api/v1/activity?group_id=" + b, ""},
		{"meal plan", http.MethodGet, "/api/v1/meal-plans/" + w.mealPlanB.ID.String(), ""},
		{"event stream", http.MethodGet, "/api/v1/events?group_id=" + b, ""},
		{"list in body group", http.MethodPost, "/api/v1/lists", `{"group_id":"` + b + `","name":"planted","type":"shopping"}`},
	} {
		rec := w.do(t, c.method, c.path, c.body, token, w.headerA)
		assert.Equalf(t, http.StatusForbidden, rec.Code, "%s: %s %s -> %s", c.name, c.method, c.path, rec.Body.String())
	}
	_, err = newTestListRepo().GetListByID(context.Background(), w.listB.ID)
	require.NoError(t, err, "B's list survived")
	var planted int
	require.NoError(t, testDB.QueryRow(context.Background(), "SELECT count(*) FROM lists WHERE group_id = $1", w.b.ID).Scan(&planted))
	require.Equal(t, 1, planted, "no list was created in B")

	// The credential still works in its own household.
	a := w.a.ID.String()
	for _, c := range []struct {
		method, path, body string
		want               int
	}{
		{http.MethodGet, "/api/v1/lists/" + w.listA.ID.String() + "/items", "", http.StatusOK},
		{http.MethodGet, "/api/v1/groups/" + a + "/weekly-summary", "", http.StatusOK},
		{http.MethodGet, "/api/v1/activity?group_id=" + a, "", http.StatusOK},
		{http.MethodPost, "/api/v1/lists", `{"group_id":"` + a + `","name":"Hardware","type":"shopping"}`, http.StatusCreated},
	} {
		rec := w.do(t, c.method, c.path, c.body, token, w.headerA)
		require.Equalf(t, c.want, rec.Code, "%s %s -> %s", c.method, c.path, rec.Body.String())
	}

	srv := httptest.NewServer(w.router) // a stream takes its connection over
	defer srv.Close()
	code, _ := openFrames(t, srv, w.a.ID, token, "")
	require.Equal(t, http.StatusOK, code)

	// The person's app session is not scoped.
	rec = w.do(t, http.MethodGet, "/api/v1/lists/"+w.listB.ID.String()+"/items", "", w.sessionToken, nil)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
}

// A widget credential covers the households its owner belonged to when it
// was issued; a household joined later stays out of its reach until the app
// issues a new one.
func TestCredentialScope_WidgetMissesHouseholdJoinedAfterIssue(t *testing.T) {
	w := newScopeWorld(t)
	ctx := context.Background()
	require.NoError(t, newTestGroupRepo().EndMembership(ctx, mustMembership(t, w.b.ID, w.user.ID).ID))
	_, widget, err := w.credentials.IssueWidgetCredential(ctx, w.user.ID, "install-0001")
	require.NoError(t, err)
	addTestMembership(t, w.b.ID, w.user.ID, "member")

	add := `{"name":"Oat milk","quantity":1}`
	rec := w.do(t, http.MethodPost, "/api/v1/lists/"+w.listB.ID.String()+"/items", add, widget, w.headerA)
	require.Equal(t, http.StatusForbidden, rec.Code, rec.Body.String())
	rec = w.do(t, http.MethodPost, "/api/v1/lists/"+w.listA.ID.String()+"/items", add, widget, w.headerA)
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
}

func mustMembership(t *testing.T, groupID, userID uuid.UUID) *models.GroupMembership {
	t.Helper()
	m, err := newTestGroupRepo().GetMembership(context.Background(), groupID, userID)
	require.NoError(t, err)
	return m
}
