package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A list's card counts what is on the list, ticked lines too and deleted ones
// not, and says 0 for an empty one.
func TestLists_CardsCountTheirItems(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "cards@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := newRetryHousehold(t, user, "Home")

	newList := func(name string, items ...string) (string, []models.ListItem) {
		rec := execRequest(t, router, http.MethodPost, "/api/v1/lists", map[string]any{
			"group_id": group.ID, "name": name, "type": "shopping",
		}, token)
		requireStatus(t, rec, http.StatusCreated)
		var list models.List
		parseJSONResponse(t, rec, &list)
		made := make([]models.ListItem, len(items))
		for i, item := range items {
			rec := execRequest(t, router, http.MethodPost, "/api/v1/lists/"+list.ID.String()+"/items",
				map[string]any{"name": item}, token)
			requireStatus(t, rec, http.StatusCreated)
			parseJSONResponse(t, rec, &made[i])
		}
		return list.ID.String(), made
	}
	tick := func(list string, item models.ListItem) {
		rec := execRequest(t, router, http.MethodPatch, "/api/v1/lists/"+list+"/items/"+item.ID.String(),
			map[string]any{"checked": true}, token)
		requireStatus(t, rec, http.StatusOK)
	}

	long, lines := newList("Long", "milk", "bread", "eggs", "rice", "salt", "tea", "jam")
	tick(long, lines[0])
	rec := execRequest(t, router, http.MethodDelete, "/api/v1/lists/"+long+"/items/"+lines[1].ID.String(), nil, token)
	require.Less(t, rec.Code, 300)
	done, bought := newList("Done", "soap")
	tick(done, bought[0])
	empty, _ := newList("Empty")

	rec = execRequest(t, router, http.MethodGet, "/api/v1/lists?group_id="+group.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var cards []struct {
		ID          string   `json:"id"`
		ItemCount   *int     `json:"item_count"`
		ItemPreview []string `json:"item_preview"`
	}
	parseJSONResponse(t, rec, &cards)
	require.Len(t, cards, 3)
	for _, card := range cards {
		require.NotNil(t, card.ItemCount, "a list without a count")
		switch card.ID {
		case long:
			require.Equal(t, 6, *card.ItemCount)
			require.Equal(t, []string{"eggs", "rice", "salt", "tea"}, card.ItemPreview[:4])
			require.NotContains(t, card.ItemPreview, "milk")
		case done:
			require.Equal(t, 1, *card.ItemCount)
			require.Equal(t, []string{"soap"}, card.ItemPreview)
		case empty:
			require.Zero(t, *card.ItemCount)
			require.Empty(t, card.ItemPreview)
		}
	}
}
