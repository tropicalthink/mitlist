package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Households where people come and go (D-55): someone leaves with an open
// balance, a pending chore turn, a claimed item and a dinner to cook; someone
// arrives; someone comes back. Every request goes through the production
// wiring (container services, hub, chore rotation sync).

type churnPerson struct {
	id  uuid.UUID
	tok string
}

type churnHouse struct {
	t      *testing.T
	router http.Handler
	gid    uuid.UUID
	people map[string]churnPerson
}

// newChurnHouse makes a household run by the first name, with the others
// joined in order.
func newChurnHouse(t *testing.T, names ...string) *churnHouse {
	t.Helper()
	clearTables(t)
	router, _ := scaleRouter(t, &scaleTracer{})
	h := &churnHouse{t: t, router: router, people: map[string]churnPerson{}}
	for _, name := range names {
		h.addPerson(name)
	}
	h.gid = createGroupViaAPI(t, router, h.people[names[0]].tok, "Hall")
	for _, name := range names[1:] {
		h.join(name)
	}
	return h
}

func (h *churnHouse) addPerson(name string) churnPerson {
	u := createTestUser(h.t, "churn-"+name+"@example.com", "Password123!")
	_, err := testDB.Exec(context.Background(), "UPDATE users SET first_name = $1, last_name = '' WHERE id = $2", name, u.ID)
	require.NoError(h.t, err)
	p := churnPerson{id: u.ID, tok: generateTestToken(u.ID)}
	h.people[name] = p
	return p
}

// join lets name in with a code the household's first member mints now.
func (h *churnHouse) join(name string) {
	h.t.Helper()
	if _, ok := h.people[name]; !ok {
		h.addPerson(name)
	}
	var admin churnPerson
	require.NoError(h.t, testDB.QueryRow(context.Background(), "SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL ORDER BY COALESCE(first_joined_at, joined_at), user_id LIMIT 1", h.gid).Scan(&admin.id))
	for _, p := range h.people {
		if p.id == admin.id {
			admin = p
		}
	}
	code := mintInviteViaAPI(h.t, h.router, admin.tok, h.gid)
	requireStatus(h.t, joinViaAPI(h.t, h.router, h.people[name].tok, code), http.StatusOK)
}

func (h *churnHouse) leave(name string) {
	h.t.Helper()
	p := h.people[name]
	h.ok("DELETE", "/groups/"+h.gid.String()+"/members/"+p.id.String(), nil, name)
}

// ok sends a request as name and requires a 2xx answer.
func (h *churnHouse) ok(method, path string, body any, name string) *httptest.ResponseRecorder {
	h.t.Helper()
	rec := execRequest(h.t, h.router, method, "/api/v1"+path, body, h.people[name].tok)
	require.Truef(h.t, rec.Code >= 200 && rec.Code < 300, "%s %s as %s: %d %s", method, path, name, rec.Code, rec.Body.String())
	return rec
}

func (h *churnHouse) expense(payer string, amount int64, between ...string) uuid.UUID {
	h.t.Helper()
	splits := make([]map[string]any, len(between))
	for i, name := range between {
		splits[i] = map[string]any{"user_id": h.people[name].id}
	}
	rec := h.ok("POST", "/expenses", map[string]any{
		"group_id": h.gid, "payer_id": h.people[payer].id, "amount": amount, "description": "Shared by " + payer,
		"category": "groceries", "currency": "USD", "date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal", "splits": splits,
	}, payer)
	var e models.Expense
	parseJSONResponse(h.t, rec, &e)
	return e.ID
}

// balances is the household's finance summary as name reads it: each
// person's total by first name, and the names it gives them.
func (h *churnHouse) balances(name string) (map[string]int64, map[string]string) {
	h.t.Helper()
	var summary models.FinanceSummary
	parseJSONResponse(h.t, h.ok("GET", "/finance/summary?group_id="+h.gid.String(), nil, name), &summary)
	totals, names := map[string]int64{}, map[string]string{}
	for _, b := range summary.Balances {
		for n, p := range h.people {
			if p.id == b.UserID {
				totals[n] = b.Total
				names[n] = b.DisplayName
			}
		}
	}
	return totals, names
}

// A leaver's claim on a list item no longer holds it: the item is open for
// whoever shops next.
func TestChurn_LeaverClaimsAreReleased(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai")
	var list models.List
	parseJSONResponse(t, h.ok("POST", "/lists", map[string]any{"group_id": h.gid, "name": "Shop", "type": "shopping"}, "ana"), &list)
	claimed := map[string]uuid.UUID{}
	for _, name := range []string{"ben", "cai"} {
		var item models.ListItem
		parseJSONResponse(t, h.ok("POST", "/lists/"+list.ID.String()+"/items", map[string]any{"name": "for " + name, "quantity": 1}, "ana"), &item)
		h.ok("POST", "/lists/"+list.ID.String()+"/items/"+item.ID.String()+"/claim", nil, name)
		claimed[name] = item.ID
	}

	h.leave("ben")

	var items []models.ListItem
	parseJSONResponse(t, h.ok("GET", "/lists/"+list.ID.String()+"/items", nil, "cai"), &items)
	holder := map[uuid.UUID]*uuid.UUID{}
	for _, it := range items {
		holder[it.ID] = it.ClaimedBy
	}
	require.Len(t, holder, 2)
	require.Nil(t, holder[claimed["ben"]], "a claim of someone who left still holds the item")
	require.NotNil(t, holder[claimed["cai"]], "a claim of someone still there was dropped")
	require.Equal(t, h.people["cai"].id, *holder[claimed["cai"]])
}

// Dinners a leaver was down to cook from today on have no cook (the
// household picks again); a dinner they already cooked still names them.
func TestChurn_LeaverDinnersFromTodayLoseTheirCook(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai")
	recipe := uuid.New()
	_, err := testDB.Exec(context.Background(), "INSERT INTO recipes (id, user_id, title, servings, group_id, visibility, created_at, updated_at) VALUES ($1, $2, 'Dal', 4, $3, 'household', now(), now())", recipe, h.people["ana"].id, h.gid)
	require.NoError(t, err)
	dinner := func(day time.Time, cook string) uuid.UUID {
		var mp models.MealPlan
		parseJSONResponse(t, h.ok("POST", "/meal-plans", map[string]any{
			"group_id": h.gid, "date": day.Format("2006-01-02"), "slot": "dinner", "recipe_id": recipe, "servings": 4, "cook_user_id": h.people[cook].id,
		}, "ana"), &mp)
		return mp.ID
	}
	past := dinner(time.Now().AddDate(0, 0, -2), "ben")
	future := dinner(time.Now().AddDate(0, 0, 3), "ben")
	cais := dinner(time.Now().AddDate(0, 0, 4), "cai")

	h.leave("ben")

	cook := func(id uuid.UUID) *uuid.UUID {
		var mp models.MealPlan
		parseJSONResponse(t, h.ok("GET", "/meal-plans/"+id.String(), nil, "cai"), &mp)
		return mp.CookUserID
	}
	require.Nil(t, cook(future), "a dinner after they left is still theirs to cook")
	require.Equal(t, h.people["ben"].id, *cook(past), "a dinner they cooked lost its cook")
	require.Equal(t, h.people["cai"].id, *cook(cais), "someone else's dinner lost its cook")
}

// What a leaver owes stays on the household's balances under their name, the
// person they owe can settle it on their own, and the books still add up.
func TestChurn_LeaverMoneyStaysReadableAndSettleable(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai")
	h.expense("ana", 9000, "ana", "ben", "cai")
	h.leave("ben")

	totals, names := h.balances("cai")
	require.Equal(t, int64(-3000), totals["ben"], "the leaver's debt is gone from the balances")
	require.Equal(t, "ben", names["ben"])
	require.Equal(t, int64(0), totals["ana"]+totals["ben"]+totals["cai"])

	var s models.Settlement
	parseJSONResponse(t, h.ok("POST", "/finance/settlements", map[string]any{
		"group_id": h.gid, "from_user_id": h.people["ben"].id, "to_user_id": h.people["ana"].id, "amount": 3000,
	}, "ana"), &s)
	require.Equal(t, models.SettlementStatusConfirmed, s.Status, "the person owed cannot settle with someone who left")
	totals, _ = h.balances("cai")
	require.Equal(t, int64(0), totals["ben"])
	require.Equal(t, int64(-3000), totals["cai"])

	var feed struct {
		Events []models.ActivityEvent `json:"events"`
	}
	parseJSONResponse(t, h.ok("GET", "/activity?group_id="+h.gid.String()+"&limit=50", nil, "cai"), &feed)
	var named bool
	for _, e := range feed.Events {
		if e.UserID != nil && *e.UserID == h.people["ben"].id && e.UserName != nil && *e.UserName == "ben" {
			named = true
		}
	}
	require.True(t, named, "the feed no longer names the person who left")
}

// A leaver's pending chore turn goes to someone still there; someone who
// arrives later takes turns from then on, never one from before.
func TestChurn_TurnsPassOnAndArrivalsJoinTheRotation(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai")
	var chore models.Chore
	parseJSONResponse(t, h.ok("POST", "/chores", map[string]any{
		"group_id": h.gid, "name": "Bins", "rotation_type": "schedule", "frequency": "weekly", "assignment_type": "round-robin",
	}, "ana"), &chore)
	pending := func() uuid.UUID {
		var current []models.CurrentChore
		parseJSONResponse(t, h.ok("GET", "/chores/current?group_id="+h.gid.String()+"&limit=100&offset=0", nil, "ana"), &current)
		require.Len(t, current, 1)
		require.NotNil(t, current[0].PendingAssignment)
		return current[0].PendingAssignment.UserID
	}
	complete := func() {
		h.ok("POST", "/chores/"+chore.ID.String()+"/complete", map[string]any{}, "ana")
	}
	for i := 0; pending() != h.people["ben"].id; i++ {
		require.Less(t, i, 3, "ben never got a turn")
		complete()
	}

	h.leave("ben")
	holder := pending()
	require.Contains(t, []uuid.UUID{h.people["ana"].id, h.people["cai"].id}, holder, "the turn stayed with someone who left")

	h.join("dev")
	seen := map[uuid.UUID]bool{}
	for i := 0; i < 3; i++ {
		complete()
		seen[pending()] = true
	}
	require.True(t, seen[h.people["dev"].id], "someone who arrived never gets a turn")
	require.False(t, seen[h.people["ben"].id], "someone who left got a turn")
}

// Coming back reuses the person's membership: they are on the roster once,
// their old balance is theirs again, and nothing shared while they were away
// is put on them.
func TestChurn_ReturningMemberComesBackCleanly(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai")
	h.expense("ana", 9000, "ana", "ben", "cai")
	h.leave("ben")
	h.expense("cai", 4000, "ana", "cai")
	h.join("ben")

	var roster []models.GroupMemberProfile
	parseJSONResponse(t, h.ok("GET", "/groups/"+h.gid.String()+"/members?include_former=true", nil, "cai"), &roster)
	var bens int
	for _, p := range roster {
		if p.UserID == h.people["ben"].id {
			bens++
			require.Nil(t, p.LeftAt, "ben is back but still listed as gone")
		}
	}
	require.Equal(t, 1, bens, "ben is on the roster more than once")

	totals, _ := h.balances("ben")
	require.Equal(t, int64(-3000), totals["ben"], "ben's balance from before is not his again, or the expense from his time away landed on him")
	require.Equal(t, int64(0), totals["ana"]+totals["ben"]+totals["cai"])
}
