package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A list's lines are read into one place and copied out: none may show the
// price, note or tick of the line read before or after it.
func TestEachListItemKeepsItsOwnValues(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "own-values@example.com", "Password123!")
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: time.Now(), UpdatedAt: time.Now()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	repo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now(), UpdatedAt: time.Now()}
	require.NoError(t, repo.CreateList(ctx, list))
	for i, set := range []string{
		"price_cents = 250, note = 'ripe', checked = true, checked_at = now(), checked_by = added_by",
		"price_cents = NULL",
		"price_cents = 99, note = 'two'",
	} {
		item := &models.ListItem{ListID: list.ID, Name: "Thing", Unit: string(rune('a' + i)), Quantity: 1, Position: i, AddedBy: &user.ID}
		require.NoError(t, repo.CreateItem(ctx, item))
		_, err := testDB.Exec(ctx, "UPDATE list_items SET "+set+" WHERE id = $1", item.ID)
		require.NoError(t, err)
	}

	one, err := repo.ListItemsByList(ctx, list.ID, 0, 0)
	require.NoError(t, err)
	many, err := repo.ListItemsByListIDs(ctx, []uuid.UUID{list.ID})
	require.NoError(t, err)
	for name, items := range map[string][]models.ListItem{"one list": one, "several": many[list.ID]} {
		t.Run(name, func(t *testing.T) {
			require.Len(t, items, 3)
			require.NotNil(t, items[0].PriceCents)
			assert.EqualValues(t, 250, *items[0].PriceCents)
			assert.True(t, items[0].Checked)
			assert.Nil(t, items[1].PriceCents)
			assert.False(t, items[1].Checked)
			require.NotNil(t, items[2].PriceCents)
			assert.EqualValues(t, 99, *items[2].PriceCents)
		})
	}
}
