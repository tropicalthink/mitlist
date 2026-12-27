package handlers

import (
	"context"
	"fmt"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// countingDB counts the statements sent through it.
type countingDB struct {
	repositories.DBTX
	n atomic.Int64
}

func (c *countingDB) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	c.n.Add(1)
	return c.DBTX.QueryRow(ctx, sql, args...)
}

func (c *countingDB) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	c.n.Add(1)
	return c.DBTX.Query(ctx, sql, args...)
}

func (c *countingDB) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	c.n.Add(1)
	return c.DBTX.Exec(ctx, sql, args...)
}

// A widget snapshot of one household is a handful of statements: it is
// fetched by every installed widget on every refresh push.
func TestWidgetSnapshot_QueryBudget(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "widget-budget@example.com", "Password123!")
	now := time.Now().UTC()
	group := &models.Group{ID: uuid.New(), Name: "Flat", CreatedBy: user.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestListRepo().CreateList(ctx, list))

	db := &countingDB{DBTX: testDB}
	groupRepo, listRepo, recipeRepo := repositories.NewGroupRepository(db), repositories.NewListRepository(db), repositories.NewRecipeRepo(db)
	svc := services.NewWidgetService(
		services.NewGroupService(groupRepo, repositories.NewUserRepository(db)),
		services.NewListService(listRepo, groupRepo),
		services.NewChoreService(repositories.NewChoreRepository(db), groupRepo, listRepo),
	).WithHouseholdToday(
		services.NewMealPlanService(repositories.NewMealPlanRepo(db), groupRepo, recipeRepo, listRepo),
		recipeRepo,
		services.NewFinanceService(repositories.NewFinanceRepo(db), groupRepo),
	)

	snapshot, err := svc.GetSnapshot(ctx, user, nil)
	require.NoError(t, err)
	require.Len(t, snapshot.Households, 1)
	t.Logf("widget snapshot statements: %d", db.n.Load())
	// What belongs to what is asked for at once rather than one after the
	// other: a few statements more, far fewer trips to the database (the
	// ceilings in cmd/api hold those). One of them asks whether the cleaning
	// plan's week is over, so that no widget shows last week as this week.
	require.LessOrEqual(t, db.n.Load(), int64(12))
}

// The snapshot shows a list's first open items in list order, skipping ticked
// and deleted ones, and counts every open item, not only the ones it shows.
func TestWidgetSnapshot_OpenItems(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "widget-open@example.com", "Password123!")
	now := time.Now().UTC()
	group := &models.Group{ID: uuid.New(), Name: "Flat", CreatedBy: user.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	listRepo := newTestListRepo()
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: now, UpdatedAt: now}
	require.NoError(t, listRepo.CreateList(ctx, list))

	// 60 items inserted in reverse list order; every fourth is ticked and item
	// 1 is deleted, which leaves 44 open ones, more than a widget shows.
	var open []string
	for pos := 59; pos >= 0; pos-- {
		item := &models.ListItem{ID: uuid.New(), ListID: list.ID, Name: fmt.Sprintf("item %02d", pos), Quantity: 1, Position: pos, Checked: pos%4 == 0, CreatedAt: now, UpdatedAt: now}
		require.NoError(t, listRepo.CreateItem(ctx, item))
		if pos == 1 {
			require.NoError(t, listRepo.SoftDeleteItem(ctx, item.ID))
		}
	}
	for pos := 0; pos < 60; pos++ {
		if pos%4 != 0 && pos != 1 {
			open = append(open, fmt.Sprintf("item %02d", pos))
		}
	}

	groupRepo, recipeRepo := newTestGroupRepo(), newTestRecipeRepo()
	svc := services.NewWidgetService(
		services.NewGroupService(groupRepo, newTestUserRepo()),
		services.NewListService(listRepo, groupRepo),
		services.NewChoreService(newTestChoreRepo(), groupRepo, listRepo),
	).WithHouseholdToday(
		services.NewMealPlanService(repositories.NewMealPlanRepo(testDB), groupRepo, recipeRepo, listRepo),
		recipeRepo,
		services.NewFinanceService(newTestFinanceRepo(), groupRepo),
	)
	snapshot, err := svc.GetSnapshot(ctx, user, nil)
	require.NoError(t, err)
	require.Len(t, snapshot.Households, 1)
	require.Len(t, snapshot.Households[0].Lists, 1)
	shown := snapshot.Households[0].Lists[0]
	require.Equal(t, 44, shown.OpenCount)
	var names []string
	for _, item := range shown.Items {
		names = append(names, item.Name)
	}
	require.Equal(t, open[:30], names)
}
