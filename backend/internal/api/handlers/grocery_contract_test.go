package handlers

import (
	"encoding/json"
	"net/http"
	"os"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

const groceryContract = "../../../../contracts/grocery/"

// An app from before the word list and one with it share a household. What
// each sends (old_app.json, new_app.json, written by the app's own code in
// frontend/test/words/shared_household_test.dart) goes through the real
// handlers; the graph both then read is graph.json, which that test applies
// to a phone of either kind. UPDATE_GROCERY_CONTRACT=1 rewrites it.
func TestGroceryContractOldAndNewAppShareAHousehold(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	old := createTestUser(t, "grocery-contract-old@example.com", "Password123!")
	newer := createTestUser(t, "grocery-contract-new@example.com", "Password123!")
	group := createGroceryTestGroup(t, old.ID, "Two apps")
	addTestMembership(t, group.ID, newer.ID, "member")
	base := "/groups/" + group.ID.String() + "/grocery"

	send := func(file, token string) {
		t.Helper()
		raw, err := os.ReadFile(groceryContract + file)
		require.NoError(t, err)
		var requests []struct {
			Method, Path string
			Body         json.RawMessage
		}
		require.NoError(t, json.Unmarshal(raw, &requests))
		require.NotEmpty(t, requests)
		for _, r := range requests {
			rec := execRequest(t, router, r.Method, base+r.Path, r.Body, token)
			require.Less(t, rec.Code, 300, "%s %s: %s", file, r.Path, rec.Body.String())
		}
	}
	oldToken, newToken := generateTestToken(old.ID), generateTestToken(newer.ID)
	send("old_app.json", oldToken)
	send("new_app.json", newToken)

	rec := execRequest(t, router, "GET", base+"/graph?since_version=0", nil, oldToken)
	requireStatus(t, rec, http.StatusOK)
	body := strings.NewReplacer(
		group.ID.String(), "11111111-1111-1111-1111-111111111111",
		old.ID.String(), "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
		newer.ID.String(), "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
	).Replace(rec.Body.String())
	var graph map[string]any
	require.NoError(t, json.Unmarshal([]byte(body), &graph))
	for key, value := range graph {
		rows, ok := value.([]any)
		if !ok {
			continue
		}
		for _, row := range rows {
			fields := row.(map[string]any)
			for _, name := range []string{"created_at", "updated_at", "applied_at", "last_seen_at"} {
				if fields[name] != nil {
					fields[name] = "2026-12-23T00:00:00Z"
				}
			}
			// In the zone of whatever machine runs this; the moment is what counts.
			if at, ok := fields["purchased_at"].(string); ok {
				moment, err := time.Parse(time.RFC3339, at)
				require.NoError(t, err)
				fields["purchased_at"] = moment.UTC().Format(time.RFC3339)
			}
			// The server makes an alias's id itself.
			if key == "item_aliases" {
				fields["id"] = "alias of " + fields["alias_text"].(string)
			}
		}
		sort.Slice(rows, func(i, j int) bool {
			a, _ := json.Marshal(rows[i])
			b, _ := json.Marshal(rows[j])
			return string(a) < string(b)
		})
	}
	got, err := json.MarshalIndent(graph, "", "  ")
	require.NoError(t, err)
	path := groceryContract + "graph.json"
	if os.Getenv("UPDATE_GROCERY_CONTRACT") != "" {
		require.NoError(t, os.WriteFile(path, append(got, '\n'), 0o644))
	}
	want, err := os.ReadFile(path)
	require.NoError(t, err)
	require.JSONEq(t, string(want), string(got))
}
