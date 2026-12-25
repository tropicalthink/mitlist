package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// One phone adds two milk in the moment another ticks, deletes or renames the
// milk line. The amount goes on a line of its own: put on the line as it was,
// it counted twice, once where nobody shopping would see it.
func TestAddingAnAmount_WhileTheLineGoes(t *testing.T) {
	w := newReceiptWorld(t)
	ctx := context.Background()
	for name, goes := range map[string]string{
		"ticked":  "UPDATE list_items SET checked = true WHERE id = $1",
		"deleted": "UPDATE list_items SET deleted_at = NOW() WHERE id = $1",
		"renamed": "UPDATE list_items SET name = 'something else ' || id WHERE id = $1",
	} {
		t.Run(name, func(t *testing.T) {
			line := w.addItem(t, "Milk "+name, nil)
			var had float64
			require.NoError(t, testDB.QueryRow(ctx, "SELECT quantity FROM list_items WHERE id = $1", line).Scan(&had))
			other, err := testDB.Begin(ctx)
			require.NoError(t, err)
			defer other.Rollback(ctx) //nolint:errcheck // over by then
			_, err = other.Exec(ctx, goes, line)
			require.NoError(t, err)

			add := &repositories.ItemChange{ListID: w.listID, Max: 1000,
				TopUp: &models.ListItem{ID: uuid.New(), ListID: w.listID, Name: "milk " + name, Quantity: 2, AddedBy: &w.user.ID}}
			added := make(chan error, 1)
			go func() {
				added <- changeAhead(w, add)
			}()
			time.Sleep(200 * time.Millisecond)
			require.NoError(t, other.Commit(ctx))
			require.NoError(t, <-added)

			var has float64
			require.NoError(t, testDB.QueryRow(ctx, "SELECT quantity FROM list_items WHERE id = $1", line).Scan(&has))
			assert.InDelta(t, had, has, 0, "the line that went keeps its amount")
			assert.True(t, add.Made)
			assert.NotEqual(t, line, add.Item.ID)
			assert.InDelta(t, 2, add.Item.Quantity, 0)
		})
	}
}

// changeAhead is a request of the list's owner that saves changes ahead.
func changeAhead(w receiptWorld, changes ...*repositories.ItemChange) error {
	request, end := trip.Start(context.Background())
	defer end()
	request = trip.WritesAfter(request, func(context.Context) error { return nil },
		func() []trip.Statement { return []trip.Statement{trip.Check(trip.ErrWaits, "true")} })
	_, err := newTestListRepo().ChangeItemsAhead(request, w.user.ID, changes)
	return err
}
