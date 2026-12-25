package handlers

import (
	"context"
	"net/http"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// receiptWorld is a household with a list (listOpsFixture) and an expense
// of its own, and an expense of another household.
type receiptWorld struct {
	listOpsFixture
	expense, otherExpense uuid.UUID
}

func newReceiptWorld(t *testing.T) receiptWorld {
	t.Helper()
	w := receiptWorld{listOpsFixture: newListOpsFixture(t, "receipt-ink@example.com")}
	other := &models.Group{Name: "Elsewhere", CreatedBy: w.user.ID}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), other))
	// Here, not as an expense is made: "Generate expense" holds the household
	// while it makes one.
	_, err := testDB.Exec(context.Background(), `UPDATE groups SET currency = 'EUR' WHERE id = ANY($1)`, []uuid.UUID{w.group.ID, other.ID})
	require.NoError(t, err)
	w.expense = w.createExpense(t, w.group.ID, nil)
	addTestMembership(t, other.ID, w.user.ID, "admin")
	w.otherExpense = w.createExpense(t, other.ID, nil)
	return w
}

func (w receiptWorld) createExpense(t *testing.T, group uuid.UUID, listItems []uuid.UUID) uuid.UUID {
	t.Helper()
	router, _ := newFinanceRouter(t)
	currency := "EUR"
	body := map[string]any{
		"group_id": group, "payer_id": w.user.ID, "amount": 4280, "currency": currency,
		"description": "Market", "category": "groceries", "split_user_ids": []uuid.UUID{w.user.ID},
	}
	if listItems != nil {
		body["list_item_ids"] = listItems
	}
	rec := execRequest(t, router, http.MethodPost, "/api/v1/expenses", body, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var e models.Expense
	parseJSONResponse(t, rec, &e)
	return e.ID
}

func (w receiptWorld) addItem(t *testing.T, name string, price *int) uuid.UUID {
	t.Helper()
	router, _ := newListRouter(t)
	body := map[string]any{"name": name}
	if price != nil {
		body["price_cents"] = *price
	}
	rec := execRequest(t, router, http.MethodPost, "/api/v1/lists/"+w.listID.String()+"/items", body, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var item models.ListItem
	parseJSONResponse(t, rec, &item)
	return item.ID
}

func (w receiptWorld) patchItem(t *testing.T, id uuid.UUID, body map[string]any) models.ListItem {
	t.Helper()
	router, _ := newListRouter(t)
	rec := execRequest(t, router, http.MethodPatch, "/api/v1/lists/"+w.listID.String()+"/items/"+id.String(), body, w.token)
	requireStatus(t, rec, http.StatusOK)
	var item models.ListItem
	parseJSONResponse(t, rec, &item)
	return item
}

// A receipt's tick names its expense (plans/072 thread 3); the list's read
// sends it back. An untick, a tick by hand and deleting the expense take it
// off; another household's expense is never a link.
func TestReceiptInk_TickNamesTheReceipt(t *testing.T) {
	w := newReceiptWorld(t)
	milk := w.addItem(t, "Milk", nil)

	ticked := w.patchItem(t, milk, map[string]any{"checked": true, "ticked_by_expense_id": w.expense})
	require.True(t, ticked.Checked)
	require.Equal(t, &w.expense, ticked.TickedByExpenseID)
	require.Equal(t, &w.user.ID, ticked.CheckedBy)

	router, _ := newListRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/lists/"+w.listID.String()+"/items", nil, w.token)
	requireStatus(t, rec, http.StatusOK)
	var listed []models.ListItem
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 1)
	require.Equal(t, &w.expense, listed[0].TickedByExpenseID, "the list's read sends the receipt")

	require.Equal(t, &w.expense, w.patchItem(t, milk, map[string]any{"note": "oat"}).TickedByExpenseID,
		"an edit of something else keeps the receipt")

	unticked := w.patchItem(t, milk, map[string]any{"checked": false})
	require.Nil(t, unticked.TickedByExpenseID, "an untick takes the receipt off")

	byHand := w.patchItem(t, milk, map[string]any{"checked": true})
	require.Nil(t, byHand.TickedByExpenseID, "a tick by hand is nobody's receipt")

	// The receipt's expense synced after the tick went out: a link alone
	// names it on the ticked line.
	linked := w.patchItem(t, milk, map[string]any{"ticked_by_expense_id": w.expense})
	require.Equal(t, &w.expense, linked.TickedByExpenseID)

	bread := w.addItem(t, "Bread", nil)
	foreign := w.patchItem(t, bread, map[string]any{"checked": true, "ticked_by_expense_id": w.otherExpense})
	require.True(t, foreign.Checked, "the tick is saved")
	require.Nil(t, foreign.TickedByExpenseID, "another household's expense is no link")

	open := w.addItem(t, "Eggs", nil)
	require.Nil(t, w.patchItem(t, open, map[string]any{"ticked_by_expense_id": w.expense}).TickedByExpenseID,
		"an open line has no receipt")

	finance, handler := newFinanceRouter(t)
	hub := sse.New()
	var told []string
	hub.OnPublish(func(e sse.Event) { told = append(told, e.Type) })
	handler.service.SetHub(hub)
	rec = execRequest(t, finance, http.MethodDelete, "/api/v1/expenses/"+w.expense.String(), nil, w.token)
	require.Less(t, rec.Code, 300, rec.Body.String())
	require.Contains(t, told, "list:item_updated", "open lists still said which receipt ticked the line")
	item, err := newTestListRepo().GetItemByID(context.Background(), milk)
	require.NoError(t, err)
	require.True(t, item.Checked)
	require.Nil(t, item.TickedByExpenseID, "deleting the expense drops the ink")
}

// The batch route runs the same edit.
func TestReceiptInk_ThroughListOps(t *testing.T) {
	w := newReceiptWorld(t)
	milk := w.addItem(t, "Milk", nil)
	router := newListOpsRouter(t, newTestGroupRepo(), nil)
	results := sendListOps(t, router, w.token, []map[string]any{{
		"method": http.MethodPatch, "path": "/lists/" + w.listID.String() + "/items/" + milk.String(),
		"idempotency_key": "updateItem:receipt", "body": map[string]any{"checked": true, "ticked_by_expense_id": w.expense},
	}}, nil)
	require.Len(t, results, 1)
	require.Equal(t, http.StatusOK, results[0].Status)
	item, err := newTestListRepo().GetItemByID(context.Background(), milk)
	require.NoError(t, err)
	require.Equal(t, &w.expense, item.TickedByExpenseID)
}

// The shopping trip's "Add expense" names the lines it paid for (plans/072
// thread 2): its priced lines that no expense covers are charged in it and
// the list's last expense is it; an unpriced line, a line already charged
// and a line of another household stay as they were.
func TestTripExpense_ChargesTheTripsLines(t *testing.T) {
	w := newReceiptWorld(t)
	price := 250
	milk := w.addItem(t, "Milk", &price)
	salt := w.addItem(t, "Salt", nil)
	earlier := w.addItem(t, "Coffee", &price)
	ctx := context.Background()
	_, err := testDB.Exec(ctx, `UPDATE list_items SET generated_expense_id = $2 WHERE id = $1`, earlier, w.otherExpense)
	require.NoError(t, err)

	trip := w.createExpense(t, w.group.ID, []uuid.UUID{milk, salt, earlier, uuid.New()})

	charged := func(id uuid.UUID) *uuid.UUID {
		t.Helper()
		var e *uuid.UUID
		require.NoError(t, testDB.QueryRow(ctx, `SELECT generated_expense_id FROM list_items WHERE id = $1`, id).Scan(&e))
		return e
	}
	require.Equal(t, &trip, charged(milk))
	require.Nil(t, charged(salt), "an unpriced line was not in the total")
	require.Equal(t, &w.otherExpense, charged(earlier), "a line already charged stays with its expense")
	var last *uuid.UUID
	require.NoError(t, testDB.QueryRow(ctx, `SELECT generated_expense_id FROM lists WHERE id = $1`, w.listID).Scan(&last))
	require.Equal(t, &trip, last)

	// An expense without lines touches none.
	w.createExpense(t, w.group.ID, nil)
	require.Equal(t, &trip, charged(milk))
}

// The phone may hang up (a tunnel, a timeout) once its expense is saved: the
// lines are charged all the same, for its retry is answered with the saved
// expense and nothing else would ever mark them.
func TestTripExpense_ChargesTheLinesWhenThePhoneHangsUp(t *testing.T) {
	w := newReceiptWorld(t)
	price := 250
	milk := w.addItem(t, "Milk", &price)
	expense, err := newTestFinanceRepo().GetExpenseByID(context.Background(), w.createExpense(t, w.group.ID, nil))
	require.NoError(t, err)

	gone, hangUp := context.WithCancel(context.Background())
	hangUp()
	service := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	require.NoError(t, service.ChargeListItems(gone, expense, []uuid.UUID{milk}))

	var charged *uuid.UUID
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT generated_expense_id FROM list_items WHERE id = $1`, milk).Scan(&charged))
	require.Equal(t, &expense.ID, charged)
}

// "Generate expense" saves the expense with the marks on what it charged: a
// phone that hangs up in between leaves neither, and its next try charges the
// lines once.
func TestGenerateExpense_ChargesOnceWhenThePhoneHangsUp(t *testing.T) {
	w := newReceiptWorld(t)
	price := 250
	milk := w.addItem(t, "Milk", &price)
	finance := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	gone, hangUp := context.WithCancel(context.Background())
	defer hangUp()
	generate := func(ctx context.Context, meanwhile func()) (id uuid.UUID, created bool, err error) {
		var made *models.Expense
		err = newTestListRepo().GenerateExpenseOnce(ctx, w.listID, func(now repositories.ListCharge) (*models.Expense, []models.Split, error) {
			if now.TotalCents == 0 && now.Last != nil {
				id = *now.Last
				return nil, nil, nil
			}
			meanwhile()
			var splits []models.Split
			made, splits, err = finance.EqualExpense(w.user.ID, now.TotalCents, now.Group, now.Members)
			return made, splits, err
		})
		if made != nil {
			id, created = made.ID, true
		}
		return id, created, err
	}
	expenses := func() (n int) {
		require.NoError(t, testDB.QueryRow(context.Background(), `SELECT count(*) FROM expenses WHERE group_id = $1 AND amount = 250`, w.group.ID).Scan(&n))
		return n
	}
	_, _, err := generate(gone, hangUp)
	require.Error(t, err)
	require.Zero(t, expenses())

	id, created, err := generate(context.Background(), func() {})
	require.NoError(t, err)
	require.True(t, created)
	again, created, err := generate(context.Background(), func() { t.Error("nothing is left to charge") })
	require.NoError(t, err)
	require.False(t, created)
	require.Equal(t, id, again)
	require.Equal(t, 1, expenses())
	var charged *uuid.UUID
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT generated_expense_id FROM list_items WHERE id = $1`, milk).Scan(&charged))
	require.Equal(t, &id, charged)
}

// The list cards' preview reads its open items (it scans the item columns,
// which the receipt ink added to).
func TestOpenItemsOfNewestLists_ReadsTheItemColumns(t *testing.T) {
	w := newReceiptWorld(t)
	w.addItem(t, "Milk", nil)
	open, err := newTestListRepo().OpenItemsOfNewestLists(context.Background(), w.group.ID, 10, 50, 5)
	require.NoError(t, err)
	require.Len(t, open[w.listID].Items, 1)
}

// chargedRouters are the list and finance routes of one server: both publish
// to hub.
func chargedRouters(hub *sse.Hub) (lists, finance chi.Router) {
	financeService := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	financeService.SetHub(hub)
	listService := services.NewListService(newTestListRepo(), newTestGroupRepo())
	listService.SetHub(hub)
	listService.SetExpenses(financeService)
	router := func(routes func(chi.Router)) chi.Router {
		r := chi.NewRouter()
		r.Use(testAuthMiddleware)
		r.Route("/api/v1", routes)
		return r
	}
	return router(NewListHandler(listService, nil).RegisterRoutes),
		router(NewFinanceHandler(financeService).RegisterRoutes)
}

// A line says which expense covers it, so a shopping trip does not count it
// again; it says nothing once that expense is deleted. Each change reaches
// the other phones as an item change of its list, which they refetch on.
func TestChargedLines_AreSentAndAnnounced(t *testing.T) {
	w := newReceiptWorld(t)
	price := 250
	milk := w.addItem(t, "Milk", &price)
	salt := w.addItem(t, "Salt", nil)
	hub := sse.New()
	lists, finance := chargedRouters(hub)
	events := hub.Subscribe(w.group.ID.String(), "")
	defer hub.Unsubscribe(w.group.ID.String(), events)
	list := "/api/v1/lists/" + w.listID.String()

	covered := func() map[uuid.UUID]any {
		t.Helper()
		rec := execRequest(t, lists, http.MethodGet, list+"/items", nil, w.token)
		requireStatus(t, rec, http.StatusOK)
		var rows []map[string]any
		parseJSONResponse(t, rec, &rows)
		by := map[uuid.UUID]any{}
		for _, row := range rows {
			if e, ok := row["generated_expense_id"]; ok {
				by[uuid.MustParse(row["id"].(string))] = e
			}
		}
		return by
	}
	announced := func(why string) {
		t.Helper()
		for {
			select {
			case raw := <-events:
				if strings.Contains(string(raw), "list:item_updated") {
					require.Contains(t, string(raw), w.listID.String())
					return
				}
			case <-time.After(2 * time.Second):
				t.Fatalf("%s: the other phones hear nothing", why)
			}
		}
	}

	rec := execRequest(t, lists, http.MethodPost, list+"/generate-expense", map[string]any{}, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var generated models.Expense
	parseJSONResponse(t, rec, &generated)
	require.Equal(t, map[uuid.UUID]any{milk: generated.ID.String()}, covered())
	announced("generate expense")

	ticked := w.patchItem(t, milk, map[string]any{"checked": true})
	require.Equal(t, &generated.ID, ticked.GeneratedExpenseID, "an edit's answer keeps it")

	rec = execRequest(t, finance, http.MethodDelete, "/api/v1/expenses/"+generated.ID.String(), nil, w.token)
	require.Less(t, rec.Code, 300, rec.Body.String())
	require.Empty(t, covered(), "a deleted expense covers nothing")
	announced("deleted expense")

	rec = execRequest(t, finance, http.MethodPost, "/api/v1/expenses", map[string]any{
		"group_id": w.group.ID, "payer_id": w.user.ID, "amount": 250, "currency": "EUR",
		"description": "Market", "category": "groceries", "split_user_ids": []uuid.UUID{w.user.ID},
		"list_item_ids": []uuid.UUID{milk, salt},
	}, w.token)
	requireStatus(t, rec, http.StatusCreated)
	var trip models.Expense
	parseJSONResponse(t, rec, &trip)
	require.Equal(t, map[uuid.UUID]any{milk: trip.ID.String()}, covered())
	announced("a trip's expense")
}

// Someone unticks a line while a housemate's receipt is named on it: the open
// line keeps no receipt, whichever of the two is saved first.
func TestReceiptInk_UntickedAtTheSameMoment(t *testing.T) {
	w := newReceiptWorld(t)
	ctx := context.Background()
	repo := newTestListRepo()
	for _, untickFirst := range []bool{true, false} {
		id := w.addItem(t, "Milk "+strconv.FormatBool(untickFirst), nil)
		w.patchItem(t, id, map[string]any{"checked": true})
		before, err := repo.GetItemByID(ctx, id)
		require.NoError(t, err)
		untick, named := *before, *before
		untick.Checked, untick.CheckedBy = false, nil
		named.TickedByExpenseID = &w.expense
		steps := []*models.ListItem{&untick, &named}
		if !untickFirst {
			steps[0], steps[1] = steps[1], steps[0]
		}
		for _, after := range steps {
			require.NoError(t, repo.UpdateItemFields(ctx, before, after))
		}
		item, err := repo.GetItemByID(ctx, id)
		require.NoError(t, err)
		require.False(t, item.Checked)
		require.Nil(t, item.TickedByExpenseID)
	}
}

// A line bought last time and wanted again (a recipe's or a week's shopping
// opens it) is a fresh need: it kept last time's receipt while open, and the
// expense that paid last time kept it out of the next one.
func TestReceiptInk_WantedAgain(t *testing.T) {
	w := newReceiptWorld(t)
	price := 150
	milk := w.addItem(t, "Milk", &price)
	paid := w.createExpense(t, w.group.ID, []uuid.UUID{milk})
	ticked := w.patchItem(t, milk, map[string]any{"checked": true, "ticked_by_expense_id": paid})
	require.Equal(t, &paid, ticked.TickedByExpenseID)
	require.Equal(t, &paid, ticked.GeneratedExpenseID)

	added, _, err := newTestListRepo().AddAmounts(context.Background(), uuid.Nil, w.user.ID, w.listID,
		[]models.ListItem{{Name: "milk", Quantity: 2, AddedBy: &w.user.ID}}, repositories.GroceryWords{}, func(*models.ListItem) error { return nil })
	require.NoError(t, err)
	require.Len(t, added, 1)
	require.Equal(t, milk, added[0].Item.ID)
	require.False(t, added[0].Item.Checked)
	require.Nil(t, added[0].Item.TickedByExpenseID)
	require.Nil(t, added[0].Item.GeneratedExpenseID)

	// The server's own shopping list of a week opens it by UpdateItem.
	bread := w.addItem(t, "Bread", &price)
	paid = w.createExpense(t, w.group.ID, []uuid.UUID{bread})
	again := w.patchItem(t, bread, map[string]any{"checked": true, "ticked_by_expense_id": paid})
	again.Checked = false
	require.NoError(t, newTestListRepo().UpdateItem(context.Background(), &again))
	open, err := newTestListRepo().GetItemByID(context.Background(), bread)
	require.NoError(t, err)
	require.Nil(t, open.TickedByExpenseID)
	require.Nil(t, open.GeneratedExpenseID)
}

// A chore's supplies went on lists with an amount of nothing, and ticking one
// off was refused for it: the tick was lost.
func TestList_TicksALineWithoutAnAmount(t *testing.T) {
	w := newReceiptWorld(t)
	soap := w.addItem(t, "Dish soap", nil)
	_, err := testDB.Exec(context.Background(), `UPDATE list_items SET quantity = 0 WHERE id = $1`, soap)
	require.NoError(t, err)
	require.True(t, w.patchItem(t, soap, map[string]any{"checked": true}).Checked)
	router, _ := newListRouter(t)
	rec := execRequest(t, router, http.MethodPatch, "/api/v1/lists/"+w.listID.String()+"/items/"+soap.String(), map[string]any{"quantity": -1}, w.token)
	requireStatus(t, rec, http.StatusBadRequest)
}
