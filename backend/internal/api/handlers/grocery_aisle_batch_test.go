package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Aisle feedback from the scan review screen names every scanned line, and two
// lines can be the same item ("Milch" and "milk"). The batch is saved with the
// last position given for each item instead of failing whole.
func TestAisleFeedbackNamingAnItemTwiceKeepsTheLastPosition(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	user := createTestUser(t, "grocery-aisle-twice@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := createGroceryTestGroup(t, user.ID, "Aisle Twice")
	milk := uuid.MustParse("55555555-5555-5555-5555-555555555555")
	bread := uuid.MustParse("66666666-6666-6666-6666-666666666666")

	rec := execRequest(t, router, "PATCH", "/groups/"+group.ID.String()+"/grocery/aisles", map[string]any{
		"aisles": []map[string]any{
			{"canonical_item_id": milk.String(), "store_key": "rewe", "aisle": "Dairy", "sort_order": 10},
			{"canonical_item_id": bread.String(), "store_key": "rewe", "aisle": "Bakery", "sort_order": 20},
			{"canonical_item_id": milk.String(), "store_key": "rewe", "aisle": "Dairy", "sort_order": 30},
		},
	}, token)
	requireStatus(t, rec, http.StatusOK)

	var sortOrder int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT sort_order FROM store_aisles WHERE group_id = $1 AND canonical_item_id = $2`, group.ID, milk).Scan(&sortOrder))
	assert.Equal(t, 30, sortOrder)
	var rows int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT count(*) FROM store_aisles WHERE group_id = $1`, group.ID).Scan(&rows))
	assert.Equal(t, 2, rows)
}
