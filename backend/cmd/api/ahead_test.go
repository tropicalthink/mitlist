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

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"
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
			for _, key := range append([]string{"created_at", "updated_at", "checked_at", "request_id"}, drop...) {
				delete(v, key)
			}
			for _, one := range v {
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
