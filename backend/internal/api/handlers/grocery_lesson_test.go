package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A correction reaches the lines and purchases of the word, and taking it
// back puts all of it as it was.
func TestGroceryCorrectionMovesTheWordAndCanBeTakenBack(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	ctx := context.Background()
	user := createTestUser(t, "grocery-lesson@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := createGroceryTestGroup(t, user.ID, "Grocery Lesson")
	base := "/groups/" + group.ID.String() + "/grocery"

	curd, quark, lesson := uuid.New(), uuid.New(), uuid.New()
	insertGroceryCanonicalItem(t, group.ID, curd, "Curd")
	insertGroceryCanonicalItem(t, group.ID, quark, "Quark")
	list, line, other, purchase := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	exec := func(sql string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, sql, args...)
		require.NoError(t, err)
	}
	exec(`INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')`, list, group.ID)
	exec(`INSERT INTO list_items (id, list_id, name, quantity, unit, added_by, canonical_item_id, position) VALUES ($1, $2, ' Topfen ', 1, '', $3, $4, 0)`, line, list, user.ID, curd)
	exec(`INSERT INTO list_items (id, list_id, name, quantity, unit, added_by, canonical_item_id, position) VALUES ($1, $2, 'Curd', 1, '', $3, $4, 1)`, other, list, user.ID, curd)
	exec(`INSERT INTO purchase_history (id, group_id, canonical_item_id, quantity, unit, version, purchased_at) VALUES ($1, $2, $3, 1, '', 0, now())`, purchase, group.ID, curd)

	itemOf := func(id uuid.UUID, table string) *uuid.UUID {
		t.Helper()
		var item *uuid.UUID
		require.NoError(t, testDB.QueryRow(ctx, "SELECT canonical_item_id FROM "+table+" WHERE id = $1", id).Scan(&item))
		return item
	}
	graph := func() models.GroceryGraphDelta {
		t.Helper()
		return getGroceryGraph(t, router, group.ID, token)
	}
	alias := func() *models.ItemAlias {
		for _, a := range graph().ItemAliases {
			if a.AliasText == "topfen" && a.DeletedAt == nil {
				return &a
			}
		}
		return nil
	}
	teach := func() {
		t.Helper()
		rec := execRequest(t, router, "POST", base+"/corrections", map[string]any{
			"id": lesson, "raw_text": "topfen", "kind": "alias", "scope": "household", "lang": "und",
			"canonical_item_id": quark, "canonical_item": canonicalStub(quark, "Quark", "Quark"),
			"from": curd, "purchases": []uuid.UUID{purchase},
		}, token)
		requireStatus(t, rec, http.StatusOK)
	}
	teach()
	teach() // a resend is one correction

	assert.Equal(t, &quark, itemOf(line, "list_items"))
	assert.Equal(t, &curd, itemOf(other, "list_items"), "another word keeps its item")
	assert.Equal(t, &quark, itemOf(purchase, "purchase_history"))
	require.NotNil(t, alias())
	assert.Equal(t, 1, alias().Weight)
	require.Len(t, graph().Corrections, 1)

	for range 2 {
		rec := execRequest(t, router, "DELETE", base+"/corrections/"+lesson.String(), nil, token)
		requireStatus(t, rec, http.StatusOK)
	}
	assert.Equal(t, &curd, itemOf(line, "list_items"))
	assert.Equal(t, &curd, itemOf(purchase, "purchase_history"))
	assert.Nil(t, alias())
	assert.Contains(t, string(graph().Corrections[0].CorrectedValue), "withdrawn")

	// Nobody outside the household takes its corrections back.
	stranger := createTestUser(t, "grocery-stranger@example.com", "Password123!")
	rec := execRequest(t, router, "DELETE", base+"/corrections/"+lesson.String(), nil, generateTestToken(stranger.ID))
	assert.GreaterOrEqual(t, rec.Code, 400)
}

// Taking back the newest correction leaves the one before it standing.
func TestGroceryWithdrawnCorrectionLeavesTheEarlierOne(t *testing.T) {
	clearTables(t)
	router, _ := newGroceryRouter(t)
	user := createTestUser(t, "grocery-lesson2@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := createGroceryTestGroup(t, user.ID, "Grocery Lesson Two")
	base := "/groups/" + group.ID.String() + "/grocery"

	first, second := uuid.New(), uuid.New()
	ids := []uuid.UUID{uuid.New(), uuid.New(), uuid.New()}
	for i, item := range []uuid.UUID{first, second} {
		rec := execRequest(t, router, "POST", base+"/corrections", map[string]any{
			"id": ids[i], "raw_text": "melk", "kind": "alias", "scope": "household",
			"canonical_item_id": item, "canonical_item": canonicalStub(item, "Milch", "Milk"),
		}, token)
		requireStatus(t, rec, http.StatusOK)
	}
	melk := func() *uuid.UUID {
		for _, a := range getGroceryGraph(t, router, group.ID, token).ItemAliases {
			if a.AliasText == "melk" && a.DeletedAt == nil {
				return &a.CanonicalItemID
			}
		}
		return nil
	}
	assert.Equal(t, &second, melk())
	rec := execRequest(t, router, "DELETE", base+"/corrections/"+ids[1].String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, &first, melk())

	// Refused, the alias goes; taught again, it is back.
	rec = execRequest(t, router, "POST", base+"/corrections", map[string]any{
		"id": ids[2], "raw_text": "Melk", "kind": "reject", "scope": "household",
		"canonical_item_id": first, "canonical_item": canonicalStub(first, "Milch", "Milk"),
	}, token)
	requireStatus(t, rec, http.StatusOK)
	assert.Nil(t, melk())
	rec = execRequest(t, router, "DELETE", base+"/corrections/"+ids[2].String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, &first, melk())
}
