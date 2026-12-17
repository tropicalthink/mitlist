package handlers

import (
	"context"
	"net/http"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// together runs each of fns at the same moment and waits for all of them.
func together(fns ...func()) {
	var wg sync.WaitGroup
	start := make(chan struct{})
	for _, fn := range fns {
		wg.Add(1)
		go func(fn func()) {
			defer wg.Done()
			<-start
			fn()
		}(fn)
	}
	close(start)
	wg.Wait()
}

// Item writes that arrive together, from two housemates or from two phones'
// queues, each keep what they changed: one never writes back the other's
// fields as they were before it.
func TestList_ConcurrentItemWritesKeepEachOther(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "concurrentwrites@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()

	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	newList := func(t *testing.T) *models.List {
		list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
		require.NoError(t, listRepo.CreateList(ctx, list))
		return list
	}
	newItem := func(t *testing.T, list *models.List, name string, quantity float64) *models.ListItem {
		item := &models.ListItem{ListID: list.ID, Name: name, Quantity: quantity}
		require.NoError(t, listRepo.CreateItem(ctx, item))
		return item
	}
	post := func(path string, body map[string]any) int {
		return execRequest(t, router, "POST", path, body, token).Code
	}

	t.Run("a tick and a note on one item both stay", func(t *testing.T) {
		list := newList(t)
		const n = 12
		items := make([]*models.ListItem, n)
		var fns []func()
		codes := make([]int, 2*n)
		for i := range items {
			item := newItem(t, list, "Item", 1)
			items[i] = item
			path := "/api/v1/lists/" + list.ID.String() + "/items/" + item.ID.String()
			fns = append(fns,
				func() {
					codes[2*i] = execRequest(t, router, "PATCH", path, map[string]any{"checked": true}, token).Code
				},
				func() {
					codes[2*i+1] = execRequest(t, router, "PATCH", path, map[string]any{"note": "oat"}, token).Code
				},
			)
		}
		together(fns...)
		for _, code := range codes {
			require.Equal(t, http.StatusOK, code)
		}
		for _, item := range items {
			stored, err := listRepo.GetItemByID(ctx, item.ID)
			require.NoError(t, err)
			assert.True(t, stored.Checked, "the tick was written over")
			assert.Equal(t, "oat", stored.Note, "the note was written over")
		}
	})

	t.Run("amounts taken off together all come off", func(t *testing.T) {
		list := newList(t)
		item := newItem(t, list, "Eggs", 20)
		const n = 10
		var fns []func()
		codes := make([]int, n)
		for i := 0; i < n; i++ {
			fns = append(fns, func() {
				codes[i] = post("/api/v1/lists/"+list.ID.String()+"/items/remove", map[string]any{"name": "Eggs", "amount": 1})
			})
		}
		together(fns...)
		for _, code := range codes {
			require.Equal(t, http.StatusOK, code)
		}
		stored, err := listRepo.GetItemByID(ctx, item.ID)
		require.NoError(t, err)
		assert.Equal(t, 10.0, stored.Quantity, "a removal was lost")
	})

	t.Run("a recipe's amounts added together all count", func(t *testing.T) {
		list := newList(t)
		item := newItem(t, list, "Flour", 1)
		svc := services.NewListService(listRepo, newTestGroupRepo())
		const n = 10
		var fns []func()
		errs := make([]error, n)
		for i := 0; i < n; i++ {
			fns = append(fns, func() {
				_, errs[i] = svc.AddItemsBatch(ctx, user, list.ID, []services.ListItemAmountInput{{Name: "Flour", Amount: 1}})
			})
		}
		together(fns...)
		for _, err := range errs {
			require.NoError(t, err)
		}
		stored, err := listRepo.GetItemByID(ctx, item.ID)
		require.NoError(t, err)
		assert.Equal(t, float64(1+n), stored.Quantity, "an add was lost")
	})

	t.Run("adds of a new word together make one line", func(t *testing.T) {
		list := newList(t)
		const n = 8
		var fns []func()
		codes := make([]int, n)
		for i := 0; i < n; i++ {
			fns = append(fns, func() {
				codes[i] = post("/api/v1/lists/"+list.ID.String()+"/items/add", map[string]any{"name": "Basil", "amount": 1})
			})
		}
		together(fns...)
		for _, code := range codes {
			require.Equal(t, http.StatusOK, code)
		}
		items, err := listRepo.ListItemsByList(ctx, list.ID, 0, 0)
		require.NoError(t, err)
		require.Len(t, items, 1, "the same word made more than one line")
		assert.Equal(t, float64(n), items[0].Quantity)
	})
}
