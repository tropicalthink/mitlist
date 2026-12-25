package handlers

import (
	"context"
	"fmt"
	"math/rand/v2"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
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

// The line goes and another of its name comes back in one moment: the amount
// went on neither, and the phone was answered an empty line.
func TestAddingAnAmount_WhileOneLineGoesAndAnotherComes(t *testing.T) {
	w := newReceiptWorld(t)
	ctx := context.Background()
	line, back := w.addItem(t, "Bread", nil), w.addItem(t, "bread", nil)
	_, err := testDB.Exec(ctx, "UPDATE list_items SET deleted_at = NOW() WHERE id = $1", back)
	require.NoError(t, err)
	other, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer other.Rollback(ctx) //nolint:errcheck // over by then
	_, err = other.Exec(ctx, "UPDATE list_items SET deleted_at = CASE WHEN id = $1 THEN NOW() END WHERE id IN ($1, $2)", line, back)
	require.NoError(t, err)
	added := make(chan error, 1)
	go func() {
		added <- changeAhead(w, &repositories.ItemChange{ListID: w.listID, Max: 1000,
			TopUp: &models.ListItem{ID: uuid.New(), ListID: w.listID, Name: "bread", Quantity: 2, AddedBy: &w.user.ID}})
	}()
	time.Sleep(200 * time.Millisecond)
	require.NoError(t, other.Commit(ctx))
	require.ErrorIs(t, <-added, trip.ErrWaits, "the ordinary way puts it on the line that is there")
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

// Two phones send a visit's changes to the same lines, each in an order of
// its own. Each held what the other waited for: a second went by until
// Postgres stopped one of them, and then another for each that came along.
func TestTwoVisitsToTheSameLines_DoNotWaitForEachOther(t *testing.T) {
	w := newReceiptWorld(t)
	lines := make([]uuid.UUID, 12)
	for i := range lines {
		lines[i] = w.addItem(t, fmt.Sprintf("thing %d", i), nil)
	}
	for range 6 {
		saved := make(chan error, 3)
		for range cap(saved) {
			visit := make([]*repositories.ItemChange, 0, 2*len(lines))
			for _, i := range rand.Perm(len(lines)) {
				note := uuid.NewString()
				visit = append(visit,
					&repositories.ItemChange{ListID: w.listID, ItemID: lines[i], Patch: &models.ItemPatch{Note: &note}},
					&repositories.ItemChange{ListID: w.listID, Max: 1000, TopUp: &models.ListItem{ID: uuid.New(), ListID: w.listID,
						Name: fmt.Sprintf("Thing %d", rand.IntN(len(lines))), Quantity: 1, AddedBy: &w.user.ID}})
			}
			go func() { saved <- changeAhead(w, visit...) }()
		}
		for range cap(saved) {
			require.NoError(t, <-saved)
		}
	}
}

// A tick in the moment a housemate deletes the line: the phone was told it
// was ticked, with the line as it was before.
func TestTickingALine_WhileItIsDeleted(t *testing.T) {
	w := newReceiptWorld(t)
	ctx := context.Background()
	line := w.addItem(t, "Milk", nil)
	other, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer other.Rollback(ctx) //nolint:errcheck // over by then
	_, err = other.Exec(ctx, "UPDATE list_items SET deleted_at = NOW() WHERE id = $1", line)
	require.NoError(t, err)
	ticked := make(chan error, 1)
	go func() {
		on := true
		_, _, err := services.NewListService(newTestListRepo(), newTestGroupRepo()).PatchItem(ctx, w.user, w.listID, line, &models.ItemPatch{Checked: &on})
		ticked <- err
	}()
	time.Sleep(200 * time.Millisecond)
	require.NoError(t, other.Commit(ctx))
	var gone *api.NotFoundError
	require.ErrorAs(t, <-ticked, &gone)
}

// Two copies of a visit at the same moment, on two servers: the one that comes
// second finds the line gone that the first one deleted. That is no refusal to
// answer the phone with, the change is done.
func TestARefusalForWhatTheOtherCopyDid_IsNotSaved(t *testing.T) {
	w := newReceiptWorld(t)
	ctx := middleware.WithUserID(context.Background(), w.user.ID.String())
	copyOf := func(status int) []trip.Statement {
		tries, err := middleware.NewFirstTries(ctx)
		require.NoError(t, err)
		_, ok := tries.Add(ctx, "deleteItem:1", "DELETE", "/api/v1/lists/x/items/y", nil)
		require.True(t, ok)
		tries.Answered("deleteItem:1", status, "", nil)
		return tries.Records()
	}
	require.NoError(t, trip.Save(ctx, testDB, copyOf(404)...))
	require.NoError(t, trip.Save(ctx, testDB, copyOf(204)...))
	require.Error(t, trip.Save(ctx, testDB, copyOf(404)...))
}
