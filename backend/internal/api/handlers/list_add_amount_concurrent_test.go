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
)

// Two phones topping up the same line at the same moment (two housemates
// adding "2 milk", or one phone's queued adds replayed beside another's) must
// both count: /items/add is additive, not last-write-wins.
func TestList_AddItemAmountConcurrentAddsAllCount(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "addconcurrent@example.com", "Password123!")
	token := generateTestToken(user.ID)
	ctx := context.Background()

	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: user.ID, CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Shopping", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, listRepo.CreateList(ctx, list))
	item := &models.ListItem{ListID: list.ID, Name: "Milk", Quantity: 1}
	require.NoError(t, listRepo.CreateItem(ctx, item))

	const adds = 16
	var wg sync.WaitGroup
	codes := make([]int, adds)
	start := make(chan struct{})
	for i := 0; i < adds; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			rec := execRequest(t, router, "POST", "/api/v1/lists/"+list.ID.String()+"/items/add", map[string]any{"name": "Milk", "amount": 1}, token)
			codes[i] = rec.Code
		}(i)
	}
	close(start)
	wg.Wait()
	for _, code := range codes {
		require.Equal(t, http.StatusOK, code)
	}

	stored, err := listRepo.GetItemByID(ctx, item.ID)
	require.NoError(t, err)
	assert.Equal(t, float64(1+adds), stored.Quantity, "an add was lost")
}
