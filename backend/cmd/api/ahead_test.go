package main

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"net/http"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
)

// rowsOf reads what a query finds, one line of JSON a row.
func (s *apiServer) rowsOf(t *testing.T, sql string, args ...any) string {
	t.Helper()
	rows, err := s.pool.Query(context.Background(), "SELECT to_jsonb(q)::text FROM ("+sql+") AS q", args...)
	require.NoError(t, err)
	lines, err := pgx.CollectRows(rows, pgx.RowTo[string])
	require.NoError(t, err)
	return strings.Join(lines, "\n")
}

// anID is an id within a sentence, as refusals name it.
var anID = regexp.MustCompile(`( item| list| expense| post| plan) [0-9a-f-]{36}`)

// said is an answer without what differs between twins: ids and times.
func said(a reply, drop ...string) string {
	var v any
	if json.Unmarshal(a.body, &v) != nil {
		return fmt.Sprint(a.status, " ", string(a.body))
	}
	var clean func(v any)
	clean = func(v any) {
		switch v := v.(type) {
		case map[string]any:
			for _, key := range append([]string{"created_at", "updated_at", "checked_at", "request_id", "tag"}, drop...) {
				delete(v, key)
			}
			for key, one := range v {
				if at, err := time.Parse(time.RFC3339, fmt.Sprint(one)); err == nil {
					v[key] = at.UTC()
				}
				clean(one)
			}
		case []any:
			for _, one := range v {
				clean(one)
			}
		}
	}
	clean(v)
	out, _ := json.Marshal(v)
	return fmt.Sprint(a.status, " ", anID.ReplaceAllString(string(out), "$1 some id"))
}

// An item change sent with a key is saved in one statement batch with its
// checks, one sent without a key step by step, and a batch of them all at
// once: the same changes leave the same list, and are answered the same.
func TestItemChangesEveryWayAreTheSame(t *testing.T) {
	far, near := twoServers(t)
	h := far.seed(t, "Ways"+uuid.NewString()[:6])
	far.cnt.SSEHub().Close()
	_, stranger := near.user(t, "Stranger")
	elsewhere := idOf(t, near.do("POST", v1+"/groups", map[string]any{"name": "Elsewhere", "currency": "EUR"}, stranger), "household")
	theirs := idOf(t, near.do("POST", v1+"/lists", map[string]any{"group_id": elsewhere, "name": "Theirs", "type": "shopping"}, stranger), "list")
	seed := int64(runs("MITLIST_WAYS_SEED", 1))
	rng := rand.New(rand.NewSource(seed))
	known := uuid.New()
	_, err := near.pool.Exec(context.Background(), "INSERT INTO canonical_items (group_id, id, name_en, name_de, category) VALUES ($1, $2, 'way milk', 'Milch', 'dairy')", h.ids["group"], known)
	require.NoError(t, err)

	const ways = 3 // with a key, without, in a batch
	var lists [ways]string
	for i := range lists {
		lists[i] = idOf(t, near.do("POST", v1+"/lists", map[string]any{"group_id": h.ids["group"], "name": fmt.Sprint("way ", i), "type": "shopping"}, h.ownerTok), "list")
	}
	var items [ways][]string
	pick := func(of ...any) any { return of[rng.Intn(len(of))] }
	names := []any{"Milk", " milk ", "Oat  milk", "oat milk", "Brot", "BROT", "Käse", "käse", "Eier", strings.Repeat("x", 300), ""}
	units := []any{"", "l", "L", " l"}

	type change struct {
		method, path string
		item         int
		body         map[string]any
		makes        bool
	}
	places := 5000 // no two lines are to stand in one place
	next := func() change {
		n := len(items[0])
		body := map[string]any{}
		some := func(key string, of ...any) {
			if rng.Intn(3) == 0 {
				body[key] = pick(of...)
			}
		}
		switch k := rng.Intn(10); {
		case n == 0 || k < 2:
			some("quantity", 2, 0.5, 0, -1, 1e12)
			some("unit", units...)
			some("note", "the blue one", "")
			some("price_cents", 199, -5)
			some("canonical_item_id", known)
			body["name"] = pick(names...)
			return change{"POST", "/items", -1, body, true}
		case k < 5:
			some("note", "for Sunday")
			some("unit", units...)
			some("canonical_item_id", known)
			// Not the overlong one, which this route takes: an edit of such a
			// line is then refused where the whole line is looked at.
			body["name"], body["amount"] = pick(names[:9]...), pick(1, 2.5, 0, 6e8)
			return change{"POST", "/items/add", -1, body, true}
		case k < 9:
			some("name", names...)
			some("quantity", 3, 0, 1e12)
			some("unit", units...)
			some("note", "", "ripe")
			some("price_cents", 250, -1)
			some("canonical_item_id", known)
			places++
			some("position", places)
			some("checked", true, false)
			some("checked", true, false)
			if rng.Intn(8) == 0 {
				body["expected_updated_at"] = pick("2001-01-01T00:00:00Z", "2099-01-01T00:00:00Z")
			}
			return change{"PATCH", "/items/", rng.Intn(n), body, false}
		default:
			return change{"DELETE", "/items/", rng.Intn(n), nil, false}
		}
	}
	const drop = "list_id"
	table := func(list string) string {
		return near.rowsOf(t, `SELECT name, quantity, unit, note, price_cents, canonical_item_id, checked, checked_at IS NOT NULL AS ticked,
			checked_by, added_by, position, deleted_at IS NOT NULL AS gone FROM list_items WHERE list_id = $1 ORDER BY position, gone, name, quantity, unit, note`, list)
	}
	for round := range runs("MITLIST_WAYS_ROUNDS", 40) {
		batch := make([]change, 1+rng.Intn(6))
		for i := range batch {
			batch[i] = next()
		}
		var told [ways][]string
		var made [ways][]string
		pathOf := func(way int, c change) string {
			path := "/lists/" + lists[way] + c.path
			if c.item >= 0 {
				path += items[way][c.item]
			}
			return path
		}
		hear := func(way int, c change, a reply) {
			told[way] = append(told[way], said(a, "id", drop))
			if c.makes && a.status < 300 {
				id, _ := a.json()["id"].(string)
				made[way] = append(made[way], id)
			}
		}
		for way, key := range []func() string{uuid.NewString, func() string { return "" }} {
			for _, c := range batch {
				var body any
				if c.body != nil {
					body = c.body
				}
				hear(way, c, far.send(c.method, v1+pathOf(way, c), body, h.ownerTok, key()))
			}
		}
		ops := make([]map[string]any, len(batch))
		for i, c := range batch {
			ops[i] = map[string]any{"method": c.method, "path": pathOf(2, c), "idempotency_key": uuid.NewString(), "body": c.body}
		}
		answer := far.send("POST", v1+"/lists/ops", map[string]any{"ops": ops}, h.ownerTok, "")
		var results struct {
			Results []struct {
				Status int             `json:"status"`
				Body   json.RawMessage `json:"body"`
			} `json:"results"`
		}
		require.NoError(t, json.Unmarshal(answer.body, &results), "%s", answer.body)
		require.Len(t, results.Results, len(batch), "%s", answer.body)
		for i, r := range results.Results {
			hear(2, batch[i], reply{r.Status, r.Body})
		}
		for way := 1; way < ways; way++ {
			for i := range batch {
				require.Equal(t, told[0][i], told[way][i], "seed %d round %d, change %d %+v, way %d", seed, round, i, batch[i], way)
			}
			require.Equal(t, table(lists[0]), table(lists[way]), "seed %d round %d, way %d after %+v", seed, round, way, batch)
		}
		// Which line an amount went onto is the same as well.
		require.Equal(t, len(made[0]), len(made[1]))
		for i := range made[0] {
			twin := func(way int) int {
				for at, id := range items[way] {
					if id == made[way][i] {
						return at
					}
				}
				return -1
			}
			for way := 1; way < ways; way++ {
				require.Equal(t, twin(0), twin(way), "seed %d round %d", seed, round)
			}
			if twin(0) < 0 {
				for way := range ways {
					items[way] = append(items[way], made[way][i])
				}
			}
		}
	}

	// Nobody else's list, nor an item under another list, whichever way.
	before := table(lists[0])
	live := near.rowsOf(t, "SELECT id FROM list_items WHERE list_id = $1 AND deleted_at IS NULL LIMIT 1", lists[0])
	var one struct{ ID string }
	require.NoError(t, json.Unmarshal([]byte(live), &one))
	body := map[string]any{"checked": true, "note": "mine now"}
	for _, key := range []string{"", uuid.NewString()} {
		for _, c := range []struct {
			method, path, token string
			body                any
			status              int
		}{
			{"PATCH", "/lists/" + lists[0] + "/items/" + one.ID, stranger, body, http.StatusForbidden},
			{"DELETE", "/lists/" + lists[0] + "/items/" + one.ID, stranger, nil, http.StatusForbidden},
			{"POST", "/lists/" + lists[0] + "/items", stranger, map[string]any{"name": "Salt"}, http.StatusForbidden},
			{"POST", "/lists/" + lists[0] + "/items/add", stranger, map[string]any{"name": "Salt", "amount": 1}, http.StatusForbidden},
			{"PATCH", "/lists/" + theirs + "/items/" + one.ID, stranger, body, http.StatusForbidden},
			{"DELETE", "/lists/" + theirs + "/items/" + one.ID, stranger, nil, http.StatusForbidden},
			{"PATCH", "/lists/" + theirs + "/items/" + uuid.NewString(), stranger, body, http.StatusNotFound},
			{"POST", "/lists/" + uuid.NewString() + "/items", h.ownerTok, map[string]any{"name": "Salt"}, http.StatusNotFound},
		} {
			a := far.send(c.method, v1+c.path, c.body, c.token, key)
			require.Equal(t, c.status, a.status, "%s %s with key %q: %s", c.method, c.path, key, a.body)
			if key != "" {
				key = uuid.NewString()
			}
		}
	}
	require.Equal(t, before, table(lists[0]))
}

// Expenses, notes and dinners sent with a key are saved in one round trip
// when all is well with them, and step by step without one: both leave and
// answer the same, whoever asks for whatever.
func TestEverydayWritesBothWaysAreTheSame(t *testing.T) {
	far, near := twoServers(t)
	h := far.seed(t, "Both"+uuid.NewString()[:6])
	far.cnt.SSEHub().Close()
	ctx := context.Background()
	stranger, strangerTok := near.user(t, "Stranger")
	elsewhere := idOf(t, near.do("POST", v1+"/groups", map[string]any{"name": "Elsewhere", "currency": "EUR"}, strangerTok), "household")
	g := h.ids["group"]
	gone, goneTok := near.user(t, "Gone")
	code, _ := near.do("POST", v1+"/groups/"+g+"/members", map[string]any{"role": "member"}, h.ownerTok).json()["code"].(string)
	require.Equal(t, 200, near.do("POST", v1+"/groups/join", map[string]any{"code": code}, goneTok).status)
	recipe := func(token string, group any, visibility string) string {
		return idOf(t, near.do("POST", v1+"/recipes", map[string]any{"title": "Stew", "group_id": group, "visibility": visibility, "ingredients": []any{}, "steps": []any{}}, token), "recipe")
	}
	recipes := []any{recipe(h.ownerTok, g, "household"), recipe(h.memTk, nil, "private"), recipe(strangerTok, elsewhere, "household"), uuid.New(), nil}
	require.Less(t, near.do("DELETE", v1+"/groups/"+g+"/members/"+gone.String(), nil, h.ownerTok).status, 300)

	seed := int64(runs("MITLIST_WAYS_SEED", 1))
	rng := rand.New(rand.NewSource(seed))
	pick := func(of ...any) any { return of[rng.Intn(len(of))] }
	people := []any{h.owner, h.owner, h.member, h.member, gone, stranger}
	tokens := []any{h.ownerTok, h.ownerTok, h.memTk, h.memTk, strangerTok, goneTok}

	// twins are the same thing made each way.
	type twins [2]string
	made := map[string][]twins{}
	aTwin := func(kind string) twins {
		if n := len(made[kind]); n > 0 && rng.Intn(8) > 0 {
			return made[kind][rng.Intn(n)]
		}
		no := uuid.NewString()
		return twins{no, no}
	}
	rows := map[string]string{
		"expense": `SELECT e.payer_id, e.amount, e.base_amount, e.fx_rate, e.description, e.category, e.currency, e.notes, e.created_by,
				(SELECT jsonb_agg(jsonb_build_array(s.user_id, s.amount, s.is_settled) ORDER BY s.user_id) FROM splits s WHERE s.expense_id = e.id AND s.group_id = e.group_id) AS shares,
				NULL AS deleted FROM expenses e WHERE e.id = $1
			UNION ALL SELECT d.payer_id, d.amount, NULL, NULL, d.description, NULL, d.currency, NULL, d.deleted_by, NULL, 'gone' FROM expense_deletions d WHERE d.expense_id = $1`,
		"note": `SELECT user_id, content, color, size, remind_at, reminder_sent_at, linked_entity_type, linked_entity_id, pos_x, pos_y FROM pinwall_posts WHERE id = $1`,
		"meal": `SELECT date, slot, kind, recipe_id, note, servings, cook_user_id, created_by FROM meal_plans WHERE id = $1`,
	}
	soon := time.Now().UTC().Add(48 * time.Hour).Truncate(time.Second).Format(time.RFC3339)
	sameYear := func(s string) string { return strings.ReplaceAll(s, "2028-01-", "2027-01-") }
	saved := 0
	for round := range runs("MITLIST_WAYS_ROUNDS", 300) {
		for _, id := range []uuid.UUID{h.owner, h.member, stranger, gone} {
			middleware.ResetLimit("ratelimit:user:" + id.String())
		}
		middleware.ResetLimit("ratelimit:ip:127.0.0.1")
		kind := pick("expense", "note", "meal").(string)
		token := pick(tokens...).(string)
		body := map[string]any{}
		some := func(key string, of ...any) {
			if rng.Intn(3) == 0 {
				body[key] = pick(of...)
			}
		}
		path := map[string]string{"expense": "/expenses", "note": "/pinwall/posts", "meal": "/meal-plans"}[kind]
		method, about := http.MethodPost, twins{}
		switch rng.Intn(5) {
		case 0:
			method, about = http.MethodDelete, aTwin(kind)
		case 1, 2:
			if about = aTwin(kind); kind == "expense" {
				method = http.MethodDelete // an edit has one way only
			} else if method = http.MethodPatch; kind == "note" {
				method = http.MethodPut
			}
		}
		switch {
		case method == http.MethodDelete:
			body = nil
		case kind == "expense":
			body = map[string]any{"group_id": pick(g, g, g, g, elsewhere), "payer_id": pick(people...), "amount": pick(900, 1000, 1, 0, -5, 100000000000000),
				"currency": pick("EUR", "EUR", "EUR", "USD", ""), "description": pick("Taxi", "", "Pizza")}
			some("fx_rate", 1.25)
			some("category", "transport")
			some("notes", "Milk 2.50")
			switch rng.Intn(3) {
			case 0:
				body["split_user_ids"] = []any{pick(people...), h.owner}
			case 1:
				body["split_mode"], body["splits"] = "shares", []map[string]any{{"user_id": h.owner, "shares": 2}, {"user_id": pick(people...), "shares": 1}}
			}
		case kind == "note":
			body["group_id"] = pick(g, g, g, g, g, elsewhere)
			some("color", "mint", "", "nocolour")
			some("remind_at", soon, soon, "2020-01-01T10:00:00Z", nil)
			if method == http.MethodPost {
				body["content"] = pick("Hello", "  spaced ", "", strings.Repeat("y", 2001))
				if rng.Intn(3) == 0 {
					body["linked_entity_type"], body["linked_entity_id"] = "list", pick(h.ids["list"], uuid.New())
				}
				break
			}
			if rng.Intn(4) == 0 {
				path, body = path+"/%s/position", map[string]any{"group_id": body["group_id"], "x": pick(12.5, 0, -1), "y": pick(3, 2000000)}
				method = http.MethodPatch
				break
			}
			some("content", "Changed", " ", strings.Repeat("y", 2001))
			some("size", "large", "", "nosize")
		case kind == "meal":
			some("kind", "recipe", "leftovers", "out", "feast")
			some("recipe_id", recipes...)
			some("note", "with rice", "  ", strings.Repeat("z", 201))
			some("servings", 2, 0, 500)
			some("cook_user_id", people...)
			some("slot", "lunch", "")
			some("date", "2027-01-05", "soon")
			if method == http.MethodPost {
				body["group_id"], body["date"] = pick(g, g, g, g, elsewhere), pick("2027-01-05", "2027-01-06")
			}
		}
		if about != (twins{}) && !strings.Contains(path, "%s") {
			path += "/%s"
		}
		var told [2]string
		var ids twins
		for way, key := range []string{uuid.NewString(), ""} {
			p := path
			if about != (twins{}) {
				p = fmt.Sprintf(path, about[way])
			}
			var send any
			if body != nil {
				// A household has one meal of a kind a day and slot: the twins
				// are a year apart.
				if date, ok := body["date"].(string); ok && way == 1 {
					body["date"] = strings.Replace(date, "2027", "2028", 1)
				}
				send = body
			}
			a := far.send(method, v1+p, send, token, key)
			told[way] = sameYear(said(a, "id", "expense_id"))
			ids[way], _ = a.json()["id"].(string)
			if a.status < 300 {
				saved++
			}
		}
		say := fmt.Sprintf("seed %d round %d: %s %s %v", seed, round, method, path, body)
		require.Equal(t, told[1], told[0], say)
		if method == http.MethodPost && told[0][0] == '2' {
			about = ids
			made[kind] = append(made[kind], ids)
		}
		if about != (twins{}) {
			require.Equal(t, sameYear(near.rowsOf(t, rows[kind], about[1])), near.rowsOf(t, rows[kind], about[0]), say)
		}
	}
	require.Greater(t, saved, 40, "changes that were saved")
	var n int
	require.NoError(t, near.pool.QueryRow(ctx, "SELECT (SELECT count(*) FROM expenses WHERE group_id = $1) + (SELECT count(*) FROM pinwall_posts WHERE group_id = $1) + (SELECT count(*) FROM meal_plans WHERE group_id = $1)", elsewhere).Scan(&n))
	t.Log(n, "things in the other household, all by its own member")
	if problems := moneyProblems(t, near, g); len(problems) > 0 {
		t.Fatal(problems)
	}
}

// A connection that may see one household of its person's changes nothing in
// their others, with a key as little as without.
func TestAConnectionWritesOnlyToItsHouseholds(t *testing.T) {
	far, _ := twoServers(t)
	h := far.seed(t, "Narrow"+uuid.NewString()[:6])
	far.cnt.SSEHub().Close()
	home := func(name string) (group, list, item, note, expense, meal, recipe string) {
		group = idOf(t, far.do("POST", v1+"/groups", map[string]any{"name": name, "currency": "EUR"}, h.ownerTok), "household")
		list = idOf(t, far.do("POST", v1+"/lists", map[string]any{"group_id": group, "name": "Food", "type": "shopping"}, h.ownerTok), "list")
		item = idOf(t, far.do("POST", v1+"/lists/"+list+"/items", map[string]any{"name": "Salt", "quantity": 1}, h.ownerTok), "item")
		note = idOf(t, far.do("POST", v1+"/pinwall/posts", map[string]any{"group_id": group, "content": "Hello"}, h.ownerTok), "note")
		expense = idOf(t, far.do("POST", v1+"/expenses", map[string]any{"group_id": group, "payer_id": h.owner, "amount": 900, "currency": "EUR", "description": "Taxi", "split_user_ids": []any{h.owner}}, h.ownerTok), "expense")
		recipe = idOf(t, far.do("POST", v1+"/recipes", map[string]any{"title": "Stew", "group_id": group, "visibility": "household", "ingredients": []any{}, "steps": []any{}}, h.ownerTok), "recipe")
		meal = idOf(t, far.do("POST", v1+"/meal-plans", map[string]any{"group_id": group, "date": "2027-02-01", "slot": "dinner", "recipe_id": recipe}, h.ownerTok), "meal")
		return
	}
	for _, name := range []string{"Shut", "Open"} {
		group, list, item, note, expense, meal, recipe := home(name)
		seen := group
		if name == "Shut" {
			seen = h.ids["group"]
		}
		token, _ := far.do("POST", v1+"/auth/integration-credentials", map[string]any{"name": "HA", "group_ids": []string{seen},
			"scopes": []string{"lists:write", "pinwall:write", "finance:write", "recipes:write", "calendar:read"}}, h.ownerTok).json()["token"].(string)
		require.NotEmpty(t, token)
		leaves := func() string {
			out := ""
			for _, table := range []string{"lists", "pinwall_posts", "expenses", "meal_plans"} {
				out += far.rowsOf(t, "SELECT * FROM "+table+" WHERE group_id = $1 ORDER BY id", group)
			}
			return out + far.rowsOf(t, "SELECT * FROM list_items WHERE list_id = $1 ORDER BY id", list)
		}
		before := leaves()
		for _, key := range []bool{true, false} {
			for _, c := range []struct {
				method, path string
				body         any
			}{
				{"POST", "/lists/" + list + "/items", map[string]any{"name": "Oil", "quantity": 1}},
				{"POST", "/lists/" + list + "/items/add", map[string]any{"name": "Salt", "amount": 1}},
				{"PATCH", "/lists/" + list + "/items/" + item, map[string]any{"checked": true}},
				{"DELETE", "/lists/" + list + "/items/" + item, nil},
				{"POST", "/lists/ops", map[string]any{"ops": []any{map[string]any{"key": uuid.NewString(), "method": "PATCH",
					"path": "/lists/" + list + "/items/" + item, "body": map[string]any{"checked": true}}}}},
				{"POST", "/pinwall/posts", map[string]any{"group_id": group, "content": "Hi"}},
				{"PUT", "/pinwall/posts/" + note, map[string]any{"group_id": group, "content": "Changed"}},
				{"PUT", "/pinwall/posts/" + note + "/position", map[string]any{"group_id": group, "x": 0.5, "y": 0.5}},
				{"DELETE", "/pinwall/posts/" + note, nil},
				{"POST", "/expenses", map[string]any{"group_id": group, "payer_id": h.owner, "amount": 900, "currency": "EUR", "description": "Bus", "split_user_ids": []any{h.owner}}},
				{"DELETE", "/expenses/" + expense, nil},
				{"POST", "/meal-plans", map[string]any{"group_id": group, "date": "2027-02-02", "slot": "dinner", "recipe_id": recipe}},
				{"PATCH", "/meal-plans/" + meal, map[string]any{"servings": 3}},
				{"DELETE", "/meal-plans/" + meal, nil},
			} {
				send := ""
				if key {
					send = uuid.NewString()
				}
				r := far.send(c.method, v1+c.path+"?group_id="+seen, c.body, token, send)
				if name == "Shut" {
					if c.path != "/lists/ops" {
						require.Contains(t, []int{http.StatusForbidden, http.StatusNotFound}, r.status, "%s %s: %s", c.method, c.path, r.body)
					}
					require.Equal(t, before, leaves(), "%s %s", c.method, c.path)
				} else if key {
					t.Log(c.method, c.path, r.status, string(r.body)[:min(len(r.body), 160)]) // the ones it may do are done
				}
			}
		}
		if name == "Open" {
			require.NotEqual(t, before, leaves())
		}
	}
}
