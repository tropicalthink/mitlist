package services

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

func TestActivityService_ListActivity(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()

	user := &models.User{ID: userID, IsActive: true, IsVerified: true}

	t.Run("success returns events", func(t *testing.T) {
		activityRepo := new(mocks.MockActivityRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewActivityService(activityRepo, groupRepo)

		events := []models.ActivityEvent{
			{ID: "evt1", Type: models.ActivityTypeExpenseCreated, Title: "Groceries", GroupID: groupID, CreatedAt: time.Now()},
			{ID: "evt2", Type: models.ActivityTypeChoreCompleted, Title: "Dishes", GroupID: groupID, CreatedAt: time.Now()},
		}

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		activityRepo.On("ListActivity", ctx, groupID, models.ActivityQuery{Limit: 21}).Return(events, nil)

		page, err := svc.ListActivity(ctx, user, groupID, ActivityRead{Limit: 20})
		require.NoError(t, err)
		assert.Len(t, page.Events, 2)
		assert.Nil(t, page.Next, "everything fit: no next page")
		assert.Equal(t, "evt1", page.Events[0].ID)
		assert.Equal(t, "Groceries", page.Events[0].Title)
	})

	t.Run("non-member returns permission denied", func(t *testing.T) {
		activityRepo := new(mocks.MockActivityRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewActivityService(activityRepo, groupRepo)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.ListActivity(ctx, user, groupID, ActivityRead{Limit: 20})
		require.Error(t, err)
		activityRepo.AssertNotCalled(t, "ListActivity", mock.Anything, mock.Anything, mock.Anything)
	})

	t.Run("empty group returns an empty list", func(t *testing.T) {
		activityRepo := new(mocks.MockActivityRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewActivityService(activityRepo, groupRepo)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		activityRepo.On("ListActivity", ctx, groupID, models.ActivityQuery{Limit: 6}).Return(nil, nil)

		page, err := svc.ListActivity(ctx, user, groupID, ActivityRead{Limit: 5})
		require.NoError(t, err)
		assert.NotNil(t, page.Events, "an empty feed is [], not null")
		assert.Empty(t, page.Events)
	})

	t.Run("one more than the limit means a next page", func(t *testing.T) {
		activityRepo := new(mocks.MockActivityRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewActivityService(activityRepo, groupRepo)
		at := time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)
		events := []models.ActivityEvent{
			{ID: "a", Type: models.ActivityTypeExpenseCreated, CreatedAt: at},
			{ID: "b", Type: models.ActivityTypeExpenseCreated, CreatedAt: at.Add(-time.Hour)},
			{ID: "c", Type: models.ActivityTypeExpenseCreated, CreatedAt: at.Add(-2 * time.Hour)},
		}
		before := models.ActivityCursor{At: at.Add(time.Hour), Type: models.ActivityTypeChoreCompleted, ID: "z"}
		kinds := models.ActivityKinds{Settlements: true}

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		activityRepo.On("ListActivity", ctx, groupID, models.ActivityQuery{Limit: 3, Before: &before, Kinds: kinds}).Return(events, nil)

		page, err := svc.ListActivity(ctx, user, groupID, ActivityRead{Limit: 2, Before: &before, Include: models.ActivityIncludes{Kinds: kinds}})
		require.NoError(t, err)
		require.Len(t, page.Events, 2)
		require.NotNil(t, page.Next)
		assert.Equal(t, models.CursorOf(events[1]), *page.Next, "the next page starts after the last event sent")
	})
}

func feedEvent(id string, typ models.ActivityType, user uuid.UUID, list string, at time.Time) models.ActivityEvent {
	u := user
	return models.ActivityEvent{ID: id, Type: typ, UserID: &u, EntityType: "list", EntityId: list, Title: id, CreatedAt: at}
}

// A list filled item by item, or ticked off in the shop, is one line per
// run: the same person, the same kind, the same list, close in time.
func TestGroupActivity(t *testing.T) {
	sam, alex := uuid.New(), uuid.New()
	at := time.Date(2026, 12, 1, 18, 0, 0, 0, time.UTC)
	added, checked := models.ActivityTypeListItemAdded, models.ActivityTypeListItemChecked
	min := func(m int) time.Time { return at.Add(-time.Duration(m) * time.Minute) }

	events := []models.ActivityEvent{
		feedEvent("milk", added, sam, "groceries", min(0)),
		feedEvent("eggs", added, sam, "groceries", min(1)),
		feedEvent("bread", added, sam, "groceries", min(2)),
		// Another list breaks the run.
		feedEvent("nails", added, sam, "hardware", min(3)),
		// Another person, same list: their own line.
		feedEvent("tea", added, alex, "groceries", min(4)),
		// Ticks are not adds.
		feedEvent("t1", checked, alex, "groceries", min(5)),
		feedEvent("t2", checked, alex, "groceries", min(6)),
		// Over half an hour after the one before: a new line.
		feedEvent("t3", checked, alex, "groceries", min(40)),
		{ID: "x1", Type: models.ActivityTypeExpenseCreated, EntityType: "expense", EntityId: "e1", CreatedAt: min(41)},
		{ID: "x2", Type: models.ActivityTypeExpenseCreated, EntityType: "expense", EntityId: "e2", CreatedAt: min(42)},
	}
	lines := GroupActivity(events, 30*time.Minute)

	type got struct {
		id, oldest string
		count      int
	}
	var out []got
	for _, l := range lines {
		out = append(out, got{l.Event.ID, l.Oldest.ID, l.Event.Count})
	}
	assert.Equal(t, []got{
		{"milk", "bread", 3},
		{"nails", "nails", 0},
		{"tea", "tea", 0},
		{"t1", "t2", 2},
		{"t3", "t3", 0},
		{"x1", "x1", 0},
		{"x2", "x2", 0},
	}, out)
}

// Grouped pages never split a run they could not see the end of, and the
// next page starts after the last line's oldest event.
func TestActivityService_GroupedPaging(t *testing.T) {
	ctx := context.Background()
	groupID, userID := uuid.New(), uuid.New()
	user := &models.User{ID: userID, IsActive: true, IsVerified: true}
	sam := uuid.New()
	at := time.Date(2026, 12, 1, 18, 0, 0, 0, time.UTC)

	// 51 raw events (one over the read of 50): an expense, then a run of
	// 50 adds that the read cuts off.
	events := []models.ActivityEvent{{ID: "x", Type: models.ActivityTypeExpenseCreated, EntityType: "expense", EntityId: "e", CreatedAt: at}}
	for i := range 50 {
		events = append(events, feedEvent(uuid.NewString(), models.ActivityTypeListItemAdded, sam, "groceries", at.Add(-time.Duration(i+1)*time.Second)))
	}

	activityRepo := new(mocks.MockActivityRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewActivityService(activityRepo, groupRepo)
	groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
	activityRepo.On("ListActivity", ctx, groupID, models.ActivityQuery{Limit: 51}).Return(events, nil)

	page, err := svc.ListActivity(ctx, user, groupID, ActivityRead{Limit: 10, Include: models.ActivityIncludes{Grouped: true}})
	require.NoError(t, err)
	require.Len(t, page.Events, 1, "the cut-off run waits for the next page")
	assert.Equal(t, "x", page.Events[0].ID)
	require.NotNil(t, page.Next)
	assert.Equal(t, models.CursorOf(events[0]), *page.Next)
}

func TestActivityCursorRoundTrip(t *testing.T) {
	c := models.ActivityCursor{At: time.Date(2026, 12, 1, 18, 0, 0, 123456000, time.UTC), Type: models.ActivityTypeListItemChecked, ID: "checked:abc|d"}
	back, err := models.ParseActivityCursor(c.String())
	require.NoError(t, err)
	assert.True(t, c.At.Equal(back.At))
	assert.Equal(t, c.Type, back.Type)
	assert.Equal(t, c.ID, back.ID)

	_, err = models.ParseActivityCursor("not a cursor")
	assert.Error(t, err)
}
