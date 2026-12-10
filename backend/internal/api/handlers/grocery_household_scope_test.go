package handlers

import (
	"net/http"
	"strconv"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Catalog canonical ids are the same in every household (a v5 UUID of the
// slug), so no household may own the row another household's graph hangs on.

func catalogCanonicalID(slug string) uuid.UUID {
	return uuid.NewSHA1(uuid.NameSpaceURL, []byte("mitlist:canonical:"+slug))
}

func canonicalStub(id uuid.UUID, nameDe, nameEn string) map[string]any {
	return map[string]any{"id": id.String(), "name_de": nameDe, "name_en": nameEn, "category": "dairy", "default_unit": "l"}
}

func getGroceryGraph(t *testing.T, router http.Handler, groupID uuid.UUID, token string) models.GroceryGraphDelta {
	t.Helper()
	rec := execRequest(t, router, "GET", "/groups/"+groupID.String()+"/grocery/graph?since_version=0", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var graph models.GroceryGraphDelta
	parseJSONResponse(t, rec, &graph)
	return graph
}

func canonicalByID(graph models.GroceryGraphDelta) map[uuid.UUID]models.CanonicalItem {
	byID := map[uuid.UUID]models.CanonicalItem{}
	for _, it := range graph.CanonicalItems {
		byID[it.ID] = it
	}
	return byID
}

func TestGroceryCanonicalRowsBelongToEachHousehold(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	carol := createTestUser(t, "grocery-scope-carol@example.com", "Password123!")
	dave := createTestUser(t, "grocery-scope-dave@example.com", "Password123!")
	houseA := createGroceryTestGroup(t, carol.ID, "House A")
	houseB := createGroceryTestGroup(t, dave.ID, "House B")
	carolTok, daveTok := generateTestToken(carol.ID), generateTestToken(dave.ID)
	milk := catalogCanonicalID("milk")

	// House A sends the catalog id first, with names of its own choosing.
	rec := execRequest(t, router, "POST", "/groups/"+houseA.ID.String()+"/grocery/purchases", map[string]any{
		"events": []map[string]any{{
			"id": uuid.New().String(), "canonical_item": canonicalStub(milk, "GEKAPERT", "hijacked"),
			"quantity": 1, "unit": "l", "purchased_at": time.Now().UTC(),
		}},
	}, carolTok)
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, router, "POST", "/groups/"+houseB.ID.String()+"/grocery/corrections", map[string]any{
		"raw_text": "milchi", "kind": "alias", "canonical_item_id": milk.String(),
		"canonical_item": canonicalStub(milk, "Milch", "milk"), "lang": "de",
	}, daveTok)
	requireStatus(t, rec, http.StatusOK)

	graph := getGroceryGraph(t, router, houseB.ID, daveTok)
	require.Len(t, graph.ItemAliases, 1)
	row, ok := canonicalByID(graph)[milk]
	require.True(t, ok, "House B's graph lacks the canonical row its own alias points at")
	assert.Equal(t, houseB.ID, row.GroupID)
	assert.Equal(t, "milk", row.NameEn, "House A chose the names House B sees")

	other := getGroceryGraph(t, router, houseA.ID, carolTok)
	assert.Empty(t, other.ItemAliases, "House B's alias reached House A")
	assert.Equal(t, "hijacked", canonicalByID(other)[milk].NameEn)
}

func TestGroceryDeletingAHouseholdKeepsAnotherHouseholdsGraph(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	groupRouter, _ := newGroupRouter(t)
	carol := createTestUser(t, "grocery-delete-carol@example.com", "Password123!")
	dave := createTestUser(t, "grocery-delete-dave@example.com", "Password123!")
	houseA := createGroceryTestGroup(t, carol.ID, "House A")
	houseB := createGroceryTestGroup(t, dave.ID, "House B")
	carolTok, daveTok := generateTestToken(carol.ID), generateTestToken(dave.ID)
	milk, bread := catalogCanonicalID("milk"), catalogCanonicalID("bread")

	purchase := func(groupID uuid.UUID, token string, peers ...map[string]any) {
		t.Helper()
		rec := execRequest(t, router, "POST", "/groups/"+groupID.String()+"/grocery/purchases", map[string]any{
			"events": []map[string]any{{
				"id": uuid.New().String(), "canonical_item": canonicalStub(milk, "Milch", "milk"),
				"quantity": 1, "unit": "l", "purchased_at": time.Now().UTC(), "peers": peers,
			}},
		}, token)
		requireStatus(t, rec, http.StatusOK)
	}
	purchase(houseA.ID, carolTok, canonicalStub(bread, "Brot", "bread"))
	purchase(houseB.ID, daveTok, canonicalStub(bread, "Brot", "bread"))
	rec := execRequest(t, router, "POST", "/groups/"+houseB.ID.String()+"/grocery/corrections", map[string]any{
		"raw_text": "milchi", "kind": "alias", "canonical_item_id": milk.String(),
		"canonical_item": canonicalStub(milk, "Milch", "milk"), "lang": "de",
	}, daveTok)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, "PATCH", "/groups/"+houseB.ID.String()+"/grocery/aisles", map[string]any{
		"aisles": []map[string]any{{"canonical_item_id": milk.String(), "aisle": "Dairy", "sort_order": 1}},
	}, daveTok)
	requireStatus(t, rec, http.StatusOK)
	before := getGroceryGraph(t, router, houseB.ID, daveTok)

	rec = execRequest(t, groupRouter, "DELETE", "/api/v1/groups/"+houseA.ID.String(), nil, carolTok)
	requireStatus(t, rec, http.StatusNoContent)

	after := getGroceryGraph(t, router, houseB.ID, daveTok)
	assert.Len(t, after.ItemAliases, len(before.ItemAliases), "House B lost aliases when House A was deleted")
	assert.Len(t, after.StoreAisles, len(before.StoreAisles), "House B lost aisles when House A was deleted")
	assert.Len(t, after.ItemCooccurrence, len(before.ItemCooccurrence), "House B lost bought-together pairs when House A was deleted")
	require.Len(t, after.PurchaseHistory, 1)
	require.NotNil(t, after.PurchaseHistory[0].CanonicalItemID, "House B's purchase lost its item when House A was deleted")
	assert.Equal(t, milk, *after.PurchaseHistory[0].CanonicalItemID)
	assert.Contains(t, canonicalByID(after), milk)
	assert.Contains(t, canonicalByID(after), bread)
}

// Aisle feedback names only a canonical id. The household's graph must still
// carry a canonical row for it, whether or not another household sent it.
func TestGroceryAisleFeedbackForAnUnsentCanonical(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	dave := createTestUser(t, "grocery-aisle-dave@example.com", "Password123!")
	houseB := createGroceryTestGroup(t, dave.ID, "House B")
	daveTok := generateTestToken(dave.ID)
	butter := catalogCanonicalID("butter")

	rec := execRequest(t, router, "PATCH", "/groups/"+houseB.ID.String()+"/grocery/aisles", map[string]any{
		"aisles": []map[string]any{{"canonical_item_id": butter.String(), "aisle": "Dairy", "sort_order": 2}},
	}, daveTok)
	requireStatus(t, rec, http.StatusOK)

	graph := getGroceryGraph(t, router, houseB.ID, daveTok)
	require.Len(t, graph.StoreAisles, 1)
	require.Contains(t, canonicalByID(graph), butter)

	// The names arrive later, with the first correction or purchase.
	rec = execRequest(t, router, "POST", "/groups/"+houseB.ID.String()+"/grocery/corrections", map[string]any{
		"raw_text": "butta", "kind": "alias", "canonical_item_id": butter.String(),
		"canonical_item": canonicalStub(butter, "Butter", "butter"), "lang": "de",
	}, daveTok)
	requireStatus(t, rec, http.StatusOK)
	since := graph.MaxVersion
	rec = execRequest(t, router, "GET", "/groups/"+houseB.ID.String()+"/grocery/graph?since_version="+strconv.FormatInt(since, 10), nil, daveTok)
	requireStatus(t, rec, http.StatusOK)
	var later models.GroceryGraphDelta
	parseJSONResponse(t, rec, &later)
	assert.Equal(t, "butter", canonicalByID(later)[butter].NameEn)
}
