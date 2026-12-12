package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// A rename before 987969bd erased a list's type. When the API starts, each
// such list gets its kind back from what it holds: an item linked to a
// grocery or with a price makes it a shopping list, anything else a to-do
// list. Lists with a type are left alone; more than one batch is repaired in
// one run.
func TestBackfillUntypedLists_TypesEachListFromItsItems(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	u := createTestUser(t, "listtypes@example.com", "Password123!").ID
	g := uuid.New()
	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, q, args...)
		require.NoError(t, err, q)
	}
	exec(`INSERT INTO groups (id, name, created_by) VALUES ($1, 'Flat', $2)`, g, u)
	list := func(name, kind string) uuid.UUID {
		id := uuid.New()
		exec(`INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, $3, $4)`, id, g, name, kind)
		return id
	}
	item := func(listID uuid.UUID, name string, link *uuid.UUID, price *int) {
		exec(`INSERT INTO list_items (list_id, name, quantity, unit, canonical_item_id, price_cents, position) VALUES ($1, $2, 1, '', $3, $4, 0)`, listID, name, link, price)
	}
	milk, cents := uuid.New(), 120

	linked := list("Groceries", "")
	item(linked, "Milk", &milk, nil)
	item(linked, "Call mum", nil, nil)
	priced := list("Hardware", "")
	item(priced, "Screws", nil, &cents)
	chores := list("Weekend", "")
	item(chores, "Fix the shelf", nil, nil)
	empty := list("Ideas", "")
	todo := list("Errands", "todo")
	item(todo, "Milk", &milk, nil)
	custom := list("Packing", "custom")
	exec(`INSERT INTO lists (group_id, name, type) SELECT $1, 'Old', '' FROM generate_series(1, 5003)`, g)

	db.BackfillUntypedLists(ctx, testDB, logger.New("test"))

	kind := func(id uuid.UUID) string {
		var got string
		require.NoError(t, testDB.QueryRow(ctx, `SELECT type FROM lists WHERE id = $1`, id).Scan(&got))
		return got
	}
	require.Equal(t, "shopping", kind(linked), "an item linked to a grocery")
	require.Equal(t, "shopping", kind(priced), "an item with a price")
	require.Equal(t, "todo", kind(chores))
	require.Equal(t, "todo", kind(empty))
	require.Equal(t, "todo", kind(todo), "a typed list keeps its type")
	require.Equal(t, "custom", kind(custom))
	var untyped int
	require.NoError(t, testDB.QueryRow(ctx, `SELECT count(*) FROM lists WHERE type = ''`).Scan(&untyped))
	require.Zero(t, untyped)
}
