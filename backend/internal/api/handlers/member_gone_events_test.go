package handlers

import (
	"context"
	"net/http"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// told collects the kinds of the events hub publishes.
func told(hub *sse.Hub) func() []string {
	var mu sync.Mutex
	var kinds []string
	hub.OnPublish(func(e sse.Event) {
		mu.Lock()
		defer mu.Unlock()
		kinds = append(kinds, e.Type)
	})
	return func() []string {
		mu.Lock()
		defer mu.Unlock()
		out := slices.Clone(kinds)
		kinds = nil
		return out
	}
}

// Someone's turns and dinners pass on as they leave. An open Chores or
// Kitchen screen reads again only for an event about its own things, and went
// on showing the person who had gone.
func TestMemberGone_TellsTheScreensTheirThingsWereOn(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	hub := sse.New()
	heard := told(hub)
	groups := services.NewGroupService(newTestGroupRepo(), newTestUserRepo())
	groups.SetHub(hub)
	users := services.NewUserService(newTestUserRepo(), nil, nil, nil, nil)
	users.SetHub(hub)

	// A last day already changes who is next.
	day := time.Now().UTC().AddDate(0, 0, 9).Format(time.DateOnly)
	_, err := groups.SetMemberStay(ctx, w.alice.ID, w.group.ID, w.carol.ID, &day)
	require.NoError(t, err)
	assert.Subset(t, heard(), []string{"member:stay_changed", "chore:updated"})

	require.NoError(t, groups.RemoveMember(ctx, w.alice.ID, w.group.ID, w.carol.ID))
	assert.Subset(t, heard(), []string{"member:removed", "calendar:external_changed", "chore:updated", "meal_plan:updated"})
	require.NoError(t, users.DeleteMe(ctx, w.bob.ID))
	assert.Subset(t, heard(), []string{"member:left", "calendar:external_changed", "chore:updated", "meal_plan:updated"})
}

// After "That was me" everything the guest had names the claimer: an app
// reads all it has open again.
func TestThatWasMe_EveryOpenScreenReadsAgain(t *testing.T) {
	w := newClaimWorld(t)
	hub := sse.New()
	heard := told(hub)
	w.svc.SetHub(hub)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	heard()
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)
	kinds := heard()
	assert.Subset(t, kinds, []string{"member:removed", "expense:updated", "recurring_expense:updated", "chore:updated", "group:updated"})
	assert.Equal(t, "sse:resync", kinds[len(kinds)-1])
}

// The shares of one expense are written in one moment: the same expense read
// twice came back in two orders, and to an app that is a change.
func TestSplits_ComeInOneOrder(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	expense, now := uuid.New(), time.Now().UTC()
	execSQL(t, "INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, currency, description, category) VALUES ($1, $2, $3, 300, 300, 'EUR', 'x', 'other')", expense, w.group.ID, w.alice.ID)
	var ids []uuid.UUID
	for _, u := range []uuid.UUID{w.alice.ID, w.bob.ID, w.carol.ID} {
		id := uuid.New()
		ids = append(ids, id)
		execSQL(t, "INSERT INTO splits (id, expense_id, user_id, amount, group_id, created_at) VALUES ($1, $2, $3, 100, $4, $5)", id, expense, u, w.group.ID, now)
	}
	slices.SortFunc(ids, func(a, b uuid.UUID) int { return slices.Compare(a[:], b[:]) })
	repo := repositories.NewFinanceRepo(testDB)
	for _, moved := range ids {
		// An update puts the row elsewhere in its table.
		execSQL(t, "UPDATE splits SET is_settled = NOT is_settled WHERE id = $1", moved)
		for _, read := range []func() ([]uuid.UUID, error){
			func() (out []uuid.UUID, _ error) {
				got, err := repo.ListSplitsByExpense(ctx, expense)
				for _, s := range got {
					out = append(out, s.ID)
				}
				return out, err
			},
			func() (out []uuid.UUID, _ error) {
				got, err := repo.ListSplitsByExpenseIDs(ctx, []uuid.UUID{expense})
				for _, s := range got {
					out = append(out, s.ID)
				}
				return out, err
			},
		} {
			got, err := read()
			require.NoError(t, err)
			assert.Equal(t, ids, got)
		}
	}
}
