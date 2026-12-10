package handlers

import (
	"context"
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
	require.LessOrEqual(t, db.n.Load(), int64(11))
}
