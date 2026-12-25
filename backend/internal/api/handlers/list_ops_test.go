package handlers

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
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
	"github.com/mitlist-app/mitlist/internal/trip"
)

// countingMemberships counts the household membership lookups list writes make.
type countingMemberships struct {
	repositories.GroupRepo
	lookups int
}

func (c *countingMemberships) GetMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error) {
	c.lookups++
	return c.GroupRepo.GetMembership(ctx, groupID, userID)
}

// newListOpsRouter mounts the list routes and POST /lists/ops behind the
// idempotency middleware, as the API does.
func newListOpsRouter(t *testing.T, groups repositories.GroupRepo, hub *sse.Hub) http.Handler {
	t.Helper()
	svc := services.NewListService(newTestListRepo(), groups)
	if hub != nil {
		svc.SetHub(hub)
	}
	h := NewListHandler(svc, nil)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", func(r chi.Router) {
		r.Use(middleware.Idempotency(trip.New(testDB)))
		h.RegisterRoutes(r)
		NewListOpsHandler(h, "/api/v1", trip.New(testDB), middleware.Idempotency(trip.New(testDB))).RegisterRoutes(r)
	})
	return r
}

type listOpsFixture struct {
	user   *models.User
	token  string
	group  *models.Group
	listID uuid.UUID
}

func newListOpsFixture(t *testing.T, email string) listOpsFixture {
	t.Helper()
	clearTables(t)
	user := createTestUser(t, email, "Password123!")
	group := &models.Group{ID: uuid.New(), Name: "Flat", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), list))
	return listOpsFixture{user: user, token: generateTestToken(user.ID), group: group, listID: list.ID}
}

type sentListOpResult struct {
	Status     int             `json:"status"`
	Body       json.RawMessage `json:"body"`
	RetryAfter string          `json:"retry_after"`
}

func sendListOps(t *testing.T, router http.Handler, token string, ops []map[string]any, header map[string]string) []sentListOpResult {
	t.Helper()
	req := buildRequest(t, http.MethodPost, "/api/v1/lists/ops", map[string]any{"ops": ops}, token)
	for k, v := range header {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	var resp struct {
		Results []sentListOpResult `json:"results"`
	}
	parseJSONResponse(t, rec, &resp)
	return resp.Results
}

func createItemOp(listID uuid.UUID, key, name string) map[string]any {
	return map[string]any{
		"method": http.MethodPost, "path": "/lists/" + listID.String() + "/items",
		"idempotency_key": key, "body": map[string]any{"name": name, "quantity": 1, "unit": "", "note": ""},
	}
}

func itemIDOf(t *testing.T, result sentListOpResult) string {
	t.Helper()
	var item struct {
		ID string `json:"id"`
	}
	require.NoError(t, json.Unmarshal(result.Body, &item))
	return item.ID
}

func listItemNames(t *testing.T, listID uuid.UUID) []string {
	t.Helper()
	items, err := newTestListRepo().ListItemsByList(context.Background(), listID, 100, 0)
	require.NoError(t, err)
	names := make([]string, 0, len(items))
	for _, item := range items {
		names = append(names, item.Name)
	}
	return names
}

func TestListOps_RunsEveryOpAndAnswersEachOnItsOwn(t *testing.T) {
	f := newListOpsFixture(t, "ops-each@example.com")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)

	results := sendListOps(t, router, f.token, []map[string]any{
		createItemOp(f.listID, "createItem:a", "Milk"),
		{"method": http.MethodPatch, "path": "/lists/" + f.listID.String() + "/items/" + uuid.NewString(),
			"idempotency_key": "updateItem:gone", "body": map[string]any{"checked": true}},
		createItemOp(f.listID, "createItem:b", "Eggs"),
	}, nil)

	require.Len(t, results, 3)
	assert.Equal(t, http.StatusCreated, results[0].Status)
	assert.Equal(t, http.StatusNotFound, results[1].Status, "an op on an item the server does not have fails alone")
	assert.Equal(t, http.StatusCreated, results[2].Status)
	assert.ElementsMatch(t, []string{"Milk", "Eggs"}, listItemNames(t, f.listID))

	milk := itemIDOf(t, results[0])
	tick := sendListOps(t, router, f.token, []map[string]any{
		{"method": http.MethodPatch, "path": "/lists/" + f.listID.String() + "/items/" + milk,
			"idempotency_key": "updateItem:milk", "body": map[string]any{"checked": true}},
		{"method": http.MethodDelete, "path": "/lists/" + f.listID.String() + "/items/" + itemIDOf(t, results[2]),
			"idempotency_key": "deleteItem:eggs"},
	}, nil)
	require.Len(t, tick, 2)
	assert.Equal(t, http.StatusOK, tick[0].Status)
	assert.JSONEq(t, `true`, string(mustField(t, tick[0].Body, "checked")))
	assert.Equal(t, http.StatusNoContent, tick[1].Status)
	assert.Equal(t, []string{"Milk"}, listItemNames(t, f.listID))
}

func mustField(t *testing.T, body json.RawMessage, field string) json.RawMessage {
	t.Helper()
	var m map[string]json.RawMessage
	require.NoError(t, json.Unmarshal(body, &m))
	return m[field]
}

func TestListOps_AnOpAlreadyRunIsAnsweredFromItsFirstRun(t *testing.T) {
	f := newListOpsFixture(t, "ops-replay@example.com")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	op := createItemOp(f.listID, "createItem:once", "Bread")

	first := sendListOps(t, router, f.token, []map[string]any{op}, nil)
	again := sendListOps(t, router, f.token, []map[string]any{op, createItemOp(f.listID, "createItem:next", "Jam")}, nil)

	require.Len(t, again, 2)
	assert.Equal(t, itemIDOf(t, first[0]), itemIDOf(t, again[0]), "the retried op gets the item it created the first time")
	assert.ElementsMatch(t, []string{"Bread", "Jam"}, listItemNames(t, f.listID))

	// The same op sent alone, as an app falling back to single requests
	// would, shares the record.
	req := buildRequest(t, http.MethodPost, "/api/v1/lists/"+f.listID.String()+"/items", op["body"], f.token)
	req.Header.Set("Idempotency-Key", "createItem:once")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusCreated)
	assert.Equal(t, "true", rec.Header().Get("Idempotency-Replayed"))
	assert.ElementsMatch(t, []string{"Bread", "Jam"}, listItemNames(t, f.listID))
}

func TestListOps_StopsAtAnOpToRetrySoNothingOvertakesIt(t *testing.T) {
	f := newListOpsFixture(t, "ops-stop@example.com")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	// Another request is still running the first op (its idempotency record
	// is "processing"): it answers 409 with Retry-After.
	busy := createItemOp(f.listID, "createItem:busy", "Rice")
	body, err := json.Marshal(busy["body"])
	require.NoError(t, err)
	digest := sha256.Sum256(append([]byte("POST\n/api/v1/lists/"+f.listID.String()+"/items\n"), body...))
	_, err = testDB.Exec(context.Background(),
		`INSERT INTO request_idempotency (user_id, idempotency_key, request_hash) VALUES ($1, $2, $3)`,
		f.user.ID, "createItem:busy", hex.EncodeToString(digest[:]))
	require.NoError(t, err)

	results := sendListOps(t, router, f.token, []map[string]any{
		createItemOp(f.listID, "createItem:before", "Oats"),
		busy,
		createItemOp(f.listID, "createItem:after", "Tea"),
	}, nil)

	require.Len(t, results, 2, "the op behind the one to retry does not run")
	assert.Equal(t, http.StatusCreated, results[0].Status)
	assert.Equal(t, http.StatusConflict, results[1].Status)
	assert.NotEmpty(t, results[1].RetryAfter)
	assert.Equal(t, []string{"Oats"}, listItemNames(t, f.listID))
}

func TestListOps_LooksUpTheMembershipAtMostOncePerBatch(t *testing.T) {
	f := newListOpsFixture(t, "ops-member@example.com")
	groups := &countingMemberships{GroupRepo: newTestGroupRepo()}
	router := newListOpsRouter(t, groups, nil)

	results := sendListOps(t, router, f.token, []map[string]any{
		createItemOp(f.listID, "createItem:1", "Apples"),
		createItemOp(f.listID, "createItem:2", "Pears"),
		createItemOp(f.listID, "createItem:3", "Plums"),
	}, nil)

	require.Len(t, results, 3)
	assert.LessOrEqual(t, groups.lookups, 1, "it comes with the session check")
}

func TestListOps_RefusesSomeoneOutsideTheHousehold(t *testing.T) {
	f := newListOpsFixture(t, "ops-owner@example.com")
	stranger := createTestUser(t, "ops-stranger@example.com", "Password123!")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)

	results := sendListOps(t, router, generateTestToken(stranger.ID), []map[string]any{
		createItemOp(f.listID, "createItem:x", "Cake"),
		createItemOp(f.listID, "createItem:y", "Pie"),
	}, nil)

	require.Len(t, results, 2)
	assert.Equal(t, http.StatusForbidden, results[0].Status)
	assert.Equal(t, http.StatusForbidden, results[1].Status)
	assert.Empty(t, listItemNames(t, f.listID))
}

func TestListOps_EventsNameTheAppThatMadeTheChange(t *testing.T) {
	f := newListOpsFixture(t, "ops-events@example.com")
	hub := sse.New()
	events := hub.Subscribe(f.group.ID.String(), "")
	defer hub.Unsubscribe(f.group.ID.String(), events)
	router := newListOpsRouter(t, newTestGroupRepo(), hub)

	sendListOps(t, router, f.token, []map[string]any{createItemOp(f.listID, "createItem:tagged", "Salt")},
		map[string]string{"X-Mitlist-Client-Id": "3f6c2a9e-app-install"})
	tagged := readEventPayload(t, events)
	assert.Equal(t, "3f6c2a9e-app-install", tagged["client_id"])
	assert.Equal(t, f.listID.String(), tagged["list_id"])

	// A write without the header (an older app, the web) names no app, so
	// every device refetches as before.
	rec := execRequest(t, router, http.MethodPost, "/api/v1/lists/"+f.listID.String()+"/items",
		map[string]any{"name": "Pepper", "quantity": 1}, f.token)
	requireStatus(t, rec, http.StatusCreated)
	untagged := readEventPayload(t, events)
	_, named := untagged["client_id"]
	assert.False(t, named)
}

// The lines a queued reorder names are all gone by now: it moves nothing, and a
// repeat of it is no news to the household.
func TestReorderSentAgain_IsNotToldAgain(t *testing.T) {
	f := newListOpsFixture(t, "ops-reorder@example.com")
	hub := sse.New()
	events := hub.Subscribe(f.group.ID.String(), "")
	defer hub.Unsubscribe(f.group.ID.String(), events)
	routes := newListOpsRouter(t, newTestGroupRepo(), hub)
	router := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, end := trip.Start(r.Context()) // as middleware.Session does
		defer end()
		routes.ServeHTTP(w, r.WithContext(ctx))
	})
	reorder := []map[string]any{{"method": http.MethodPost, "path": "/lists/" + f.listID.String() + "/reorder",
		"idempotency_key": "reorder:gone", "body": map[string]any{"item_ids": []string{uuid.NewString()}}}}

	require.Equal(t, http.StatusNoContent, sendListOps(t, router, f.token, reorder, nil)[0].Status)
	readEventPayload(t, events)
	require.Equal(t, http.StatusNoContent, sendListOps(t, router, f.token, reorder, nil)[0].Status)
	select {
	case raw := <-events:
		t.Fatalf("told again: %s", raw)
	case <-time.After(200 * time.Millisecond):
	}
}

func readEventPayload(t *testing.T, events chan []byte) map[string]string {
	t.Helper()
	select {
	case raw := <-events:
		var event struct {
			Payload map[string]string `json:"payload"`
		}
		require.NoError(t, json.Unmarshal(raw, &event))
		return event.Payload
	case <-time.After(2 * time.Second):
		t.Fatal("no event published")
		return nil
	}
}

func TestListOps_RefusesScopedCredentials(t *testing.T) {
	f := newListOpsFixture(t, "ops-widget@example.com")
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	asWidget := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := middleware.WithIntegrationCredential(r.Context(), &services.CredentialIdentity{
			UserID: f.user.ID, Kind: services.CredentialKindWidget, GroupIDs: []uuid.UUID{f.group.ID},
		})
		router.ServeHTTP(w, r.WithContext(ctx))
	})

	rec := execRequest(t, asWidget, http.MethodPost, "/api/v1/lists/ops",
		map[string]any{"ops": []map[string]any{createItemOp(f.listID, "createItem:w", "Cheese")}}, f.token)

	requireStatus(t, rec, http.StatusForbidden)
	assert.Empty(t, listItemNames(t, f.listID))
}
