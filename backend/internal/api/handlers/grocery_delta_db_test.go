package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The grocery delta sends a household its own canonical items and every
// global one, each once and in version order, including a global item the
// household itself owns, and never another household's own items.
func TestGroceryDelta_SendsOwnAndGlobalCanonicalItemsOnce(t *testing.T) {
	w := newRecipeVisWorld(t)
	ctx := context.Background()
	item := func(group uuid.UUID, global bool, version int64) uuid.UUID {
		t.Helper()
		id := uuid.New()
		_, err := testDB.Exec(ctx, `INSERT INTO canonical_items (id, group_id, name_en, is_global, version) VALUES ($1, $2, 'oats', $3, $4)`, id, group, global, version)
		require.NoError(t, err)
		return id
	}
	own := item(w.flat1.ID, false, 5)
	ownGlobal := item(w.flat1.ID, true, 6)
	otherGlobal := item(w.flat2.ID, true, 7)
	item(w.flat2.ID, false, 8)

	delta, err := newTestGroceryRepo().GetDelta(ctx, w.flat1.ID, 0)
	require.NoError(t, err)
	var got []uuid.UUID
	for _, it := range delta.CanonicalItems {
		got = append(got, it.ID)
	}
	assert.Equal(t, []uuid.UUID{own, ownGlobal, otherGlobal}, got)

	delta, err = newTestGroceryRepo().GetDelta(ctx, w.flat1.ID, 6)
	require.NoError(t, err)
	require.Len(t, delta.CanonicalItems, 1)
	assert.Equal(t, otherGlobal, delta.CanonicalItems[0].ID)
}
