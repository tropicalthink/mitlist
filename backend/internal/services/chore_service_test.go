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

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

func TestChoreService_CreateChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "admin"}, nil)
		choreRepo.On("CreateChore", ctx, mock.AnythingOfType("*models.Chore")).Return(nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: uuid.New()}, {UserID: uuid.New()},
		}, nil)
		choreRepo.On("OpenTurnPointsByMember", ctx, groupID).Return(map[uuid.UUID]int{}, nil).Maybe()
		choreRepo.On("CreateRotationState", ctx, mock.AnythingOfType("*models.ChoreRotationState")).Return(nil)
		choreRepo.On("CreateAssignment", ctx, mock.AnythingOfType("*models.ChoreAssignment")).Return(nil)
		choreRepo.On("UpdateRotationState", ctx, mock.MatchedBy(func(state *models.ChoreRotationState) bool {
			return state.CurrentIndex == 1
		})).Return(nil)

		chore := &models.Chore{GroupID: groupID, Name: "Clean"}
		err := svc.CreateChore(ctx, user, chore)
		require.NoError(t, err)
	})

	t.Run("no assignment creates no initial assignment", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "admin"}, nil)
		choreRepo.On("CreateChore", ctx, mock.AnythingOfType("*models.Chore")).Return(nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: uuid.New()}, {UserID: uuid.New()},
		}, nil)
		choreRepo.On("OpenTurnPointsByMember", ctx, groupID).Return(map[uuid.UUID]int{}, nil).Maybe()
		choreRepo.On("CreateRotationState", ctx, mock.AnythingOfType("*models.ChoreRotationState")).Return(nil)

		err := svc.CreateChore(ctx, user, &models.Chore{
			GroupID:        groupID,
			Name:           "Clean",
			AssignmentType: "no-assignment",
		})
		require.NoError(t, err)
		choreRepo.AssertNotCalled(t, "CreateAssignment", mock.Anything, mock.Anything)
	})

	t.Run("member can create", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		choreRepo.On("CreateChore", ctx, mock.AnythingOfType("*models.Chore")).Return(nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: user.ID},
		}, nil)
		choreRepo.On("OpenTurnPointsByMember", ctx, groupID).Return(map[uuid.UUID]int{}, nil).Maybe()
		choreRepo.On("CreateRotationState", ctx, mock.AnythingOfType("*models.ChoreRotationState")).Return(nil)
		choreRepo.On("CreateAssignment", ctx, mock.AnythingOfType("*models.ChoreAssignment")).Return(nil)
		choreRepo.On("UpdateRotationState", ctx, mock.AnythingOfType("*models.ChoreRotationState")).Return(nil)

		err := svc.CreateChore(ctx, user, &models.Chore{GroupID: groupID, Name: "Clean"})
		require.NoError(t, err)
	})

	t.Run("not a member", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(nil, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(nil, pgx.ErrNoRows)

		err := svc.CreateChore(ctx, user, &models.Chore{GroupID: groupID, Name: "Clean"})
		require.Error(t, err)
		assert.ErrorIs(t, err, api.ErrPermissionDenied)
	})

	t.Run("missing name", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(nil, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "admin"}, nil)

		err := svc.CreateChore(ctx, user, &models.Chore{GroupID: groupID, Name: ""})
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestChoreService_GetChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

		c, err := svc.GetChore(ctx, user, choreID)
		require.NoError(t, err)
		assert.Equal(t, choreID, c.ID)
	})
}

func TestChoreService_AddSuppliesToListLinksCanonicalItems(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()
	choreID := uuid.New()
	listID := uuid.New()
	canonicalID := uuid.New()

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	listRepo := new(mocks.MockListRepo)
	svc := NewChoreService(choreRepo, groupRepo, listRepo)
	hub, events := recordEvents(t)
	svc.SetHub(hub)
	svc.SetCanonicalNameResolver(func(_ context.Context, gotGroupID uuid.UUID, name string) (*uuid.UUID, error) {
		assert.Equal(t, groupID, gotGroupID)
		assert.Equal(t, "Dish soap", name)
		return &canonicalID, nil
	})

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{
		ID:       choreID,
		GroupID:  groupID,
		Supplies: []string{"Dish soap"},
	}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).
		Return(&models.GroupMembership{Role: "member"}, nil)
	listRepo.On("GetListByID", ctx, listID).
		Return(&models.List{ID: listID, GroupID: groupID}, nil)
	listRepo.On("CreateItem", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.Name == "Dish soap" && item.Quantity == 1 &&
			item.CanonicalItemID != nil &&
			*item.CanonicalItemID == canonicalID
	})).Return(nil)

	err := svc.AddSuppliesToList(ctx, user, choreID, listID)
	require.NoError(t, err)
	listRepo.AssertExpectations(t)
	got := events()
	require.Len(t, got, 1)
	assert.Equal(t, "list:item_created", got[0].Type)
	assert.Equal(t, groupID.String(), got[0].GroupID)
	assert.Equal(t, listID.String(), got[0].Payload["list_id"])
}

func TestChoreService_GetChoreDetails(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	assignmentID := uuid.New()
	now := time.Now().UTC()
	averageHours := 36.0

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{
		ID:      choreID,
		GroupID: groupID,
		Name:    "Clean counters",
	}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	dueSoon := now.Add(24 * time.Hour)
	choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{
		ID:         assignmentID,
		ChoreID:    choreID,
		UserID:     user.ID,
		Status:     "pending",
		DueDate:    &dueSoon,
		AssignedAt: now.Add(-time.Hour),
	}, nil)
	choreRepo.On("ListAssignments", ctx, choreID, 100, 0).Return([]models.ChoreAssignment{
		{ID: assignmentID, ChoreID: choreID, UserID: user.ID, Status: "pending", DueDate: &dueSoon, AssignedAt: now.Add(-time.Hour)},
		{ID: uuid.New(), ChoreID: choreID, UserID: user.ID, Status: "completed", AssignedAt: now.Add(-48 * time.Hour), CompletedAt: ptrTime(now.Add(-47 * time.Hour))},
	}, nil)
	choreRepo.On("GetChoreStats", ctx, choreID).Return(&models.ChoreStats{
		TrackedCount:          3,
		LastTrackedAt:         ptrTime(now.Add(-47 * time.Hour)),
		LastDoneByUserID:      &user.ID,
		AverageFrequencyHours: &averageHours,
	}, nil)

	details, err := svc.GetChoreDetails(ctx, user, choreID, 7)
	require.NoError(t, err)
	assert.Equal(t, choreID, details.Chore.ID)
	assert.Equal(t, 3, details.Stats.TrackedCount)
	assert.Equal(t, "due_soon", details.DueStatus)
	assert.True(t, details.AssignedToMe)
	require.NotNil(t, details.LastAssignment)
	assert.Equal(t, "completed", details.LastAssignment.Status)
}

func TestChoreService_GetChoreDetails_NextAssignee(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	otherUserID := uuid.New()
	now := time.Now().UTC()
	due := now.Add(24 * time.Hour)

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{
		ID: choreID, GroupID: groupID, Name: "Clean counters", AssignmentType: "round-robin",
	}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{
		ChoreID: choreID, UserID: user.ID, Status: "pending", DueDate: &due, AssignedAt: now,
	}, nil)
	choreRepo.On("ListAssignments", ctx, choreID, 100, 0).Return([]models.ChoreAssignment{}, nil)
	choreRepo.On("GetChoreStats", ctx, choreID).Return(&models.ChoreStats{}, nil)
	choreRepo.On("GetRotationState", ctx, choreID).Return(&models.ChoreRotationState{
		ChoreID: choreID, MemberOrder: []uuid.UUID{user.ID, otherUserID}, CurrentIndex: 1,
	}, nil)

	details, err := svc.GetChoreDetails(ctx, user, choreID, 7)
	require.NoError(t, err)
	require.NotNil(t, details.NextAssigneeUserID)
	assert.Equal(t, otherUserID, *details.NextAssigneeUserID)
}

func TestChoreService_ListCurrentChores(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()
	choreID := uuid.New()
	assignmentID := uuid.New()
	due := time.Now().UTC().Add(24 * time.Hour)

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("ListCurrentChoresByGroup", ctx, groupID, 50, 0).Return([]models.CurrentChore{
		{
			Chore: models.Chore{ID: choreID, GroupID: groupID, Name: "Vacuum"},
			PendingAssignment: &models.ChoreAssignment{
				ID:         assignmentID,
				ChoreID:    choreID,
				UserID:     user.ID,
				Status:     "pending",
				DueDate:    &due,
				AssignedAt: time.Now().UTC(),
			},
		},
	}, "UTC", nil)

	current, err := svc.ListCurrentChores(ctx, user, groupID, 50, 0, 7)
	require.NoError(t, err)
	require.Len(t, current, 1)
	assert.True(t, current[0].AssignedToMe)
	assert.NotEmpty(t, current[0].DueStatus)
}

func TestChoreService_ListCurrentChores_NextAssignee(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()
	roundRobinID := uuid.New()
	randomID := uuid.New()
	otherUserID := uuid.New()
	due := time.Now().UTC().Add(24 * time.Hour)

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("ListCurrentChoresByGroup", ctx, groupID, 50, 0).Return([]models.CurrentChore{
		{
			Chore: models.Chore{ID: roundRobinID, GroupID: groupID, Name: "Vacuum", AssignmentType: "round-robin"},
			PendingAssignment: &models.ChoreAssignment{
				ChoreID: roundRobinID, UserID: user.ID, Status: "pending",
				DueDate: &due, AssignedAt: time.Now().UTC(),
			},
		},
		{
			// Random rotation is not predictable: no rotation-state lookup, no next.
			Chore: models.Chore{ID: randomID, GroupID: groupID, Name: "Trash", AssignmentType: "random"},
			PendingAssignment: &models.ChoreAssignment{
				ChoreID: randomID, UserID: user.ID, Status: "pending",
				DueDate: &due, AssignedAt: time.Now().UTC(),
			},
		},
	}, "UTC", nil)
	// CurrentIndex points one past the pending assignee: the next turn is other.
	choreRepo.On("GetRotationStatesByChoreIDs", ctx, []uuid.UUID{roundRobinID}).Return([]models.ChoreRotationState{
		{ChoreID: roundRobinID, MemberOrder: []uuid.UUID{user.ID, otherUserID}, CurrentIndex: 1},
	}, nil)

	current, err := svc.ListCurrentChores(ctx, user, groupID, 50, 0, 7)
	require.NoError(t, err)
	require.Len(t, current, 2)
	require.NotNil(t, current[0].NextAssigneeUserID)
	assert.Equal(t, otherUserID, *current[0].NextAssigneeUserID)
	assert.Nil(t, current[1].NextAssigneeUserID)
}

func TestChoreService_ListCurrentChores_RequiresMembership(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()

	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(nil, groupRepo, nil)

	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(nil, pgx.ErrNoRows)

	_, err := svc.ListCurrentChores(ctx, user, groupID, 50, 0, 7)
	require.Error(t, err)
	assert.ErrorIs(t, err, api.ErrPermissionDenied)
}

func TestChoreService_RotateChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	member1 := uuid.New()

	t.Run("success", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "admin"}, nil)
		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(nil, pgx.ErrNoRows)
		choreRepo.On("GetRotationState", ctx, choreID).Return(&models.ChoreRotationState{
			ChoreID: choreID, MemberOrder: []uuid.UUID{member1}, CurrentIndex: 0,
		}, nil)
		choreRepo.On("UpdateRotationState", ctx, mock.AnythingOfType("*models.ChoreRotationState")).Return(nil)
		choreRepo.On("CreateAssignment", ctx, mock.AnythingOfType("*models.ChoreAssignment")).Return(nil)

		err := svc.RotateChore(ctx, user, choreID)
		require.NoError(t, err)
	})
}

func TestChoreService_CompleteChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	member1 := uuid.New()
	assignID := uuid.New()

	t.Run("success", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{ID: assignID, ChoreID: choreID, UserID: member1}, nil)
		choreRepo.On("GetRotationState", ctx, choreID).Return(&models.ChoreRotationState{
			ChoreID: choreID, MemberOrder: []uuid.UUID{member1}, CurrentIndex: 0,
		}, nil)
		choreRepo.On("CompleteAssignmentAndAdvance", ctx, assignID, "completed", mock.AnythingOfType("time.Time"), (*string)(nil),
			mock.AnythingOfType("*models.ChoreCompletion"),
			mock.AnythingOfType("*models.ChoreRotationState"),
			mock.AnythingOfType("*models.ChoreAssignment")).Return(true, nil)

		err := svc.CompleteChore(ctx, user, choreID, nil)
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})

	t.Run("conflict when already processed", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{ID: assignID, ChoreID: choreID, UserID: member1}, nil)
		choreRepo.On("GetRotationState", ctx, choreID).Return(&models.ChoreRotationState{
			ChoreID: choreID, MemberOrder: []uuid.UUID{member1}, CurrentIndex: 0,
		}, nil)
		choreRepo.On("CompleteAssignmentAndAdvance", ctx, assignID, "completed", mock.AnythingOfType("time.Time"), (*string)(nil),
			mock.AnythingOfType("*models.ChoreCompletion"),
			mock.AnythingOfType("*models.ChoreRotationState"),
			mock.AnythingOfType("*models.ChoreAssignment")).Return(false, nil)

		err := svc.CompleteChore(ctx, user, choreID, nil)
		var conflict *api.ConflictError
		require.ErrorAs(t, err, &conflict)
	})
}

func TestChoreService_SkipChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	member1 := uuid.New()
	assignID := uuid.New()

	t.Run("success", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{ID: assignID, ChoreID: choreID, UserID: member1}, nil)
		choreRepo.On("GetRotationState", ctx, choreID).Return(&models.ChoreRotationState{
			ChoreID: choreID, MemberOrder: []uuid.UUID{member1}, CurrentIndex: 0,
		}, nil)
		choreRepo.On("CompleteAssignmentAndAdvance", ctx, assignID, "skipped", mock.AnythingOfType("time.Time"), (*string)(nil),
			(*models.ChoreCompletion)(nil),
			mock.AnythingOfType("*models.ChoreRotationState"),
			mock.AnythingOfType("*models.ChoreAssignment")).Return(true, nil)

		err := svc.SkipChore(ctx, user, choreID, nil)
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})
}

func TestChoreService_RescheduleChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	assignID := uuid.New()
	newDue := time.Now().UTC().Add(48 * time.Hour)

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{
		ID:         assignID,
		ChoreID:    choreID,
		UserID:     user.ID,
		Status:     "pending",
		AssignedAt: time.Now().UTC(),
	}, nil)
	choreRepo.On("UpdateAssignment", ctx, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		return a.ID == assignID && a.DueDate != nil && a.DueDate.Equal(newDue)
	})).Return(nil)

	err := svc.RescheduleChore(ctx, user, choreID, &newDue, nil)
	require.NoError(t, err)
}

func TestChoreService_RescheduleChore_RejectsPastDueDate(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	past := time.Now().UTC().Add(-2 * time.Hour)

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

	err := svc.RescheduleChore(ctx, user, choreID, &past, nil)
	require.Error(t, err)
	assert.IsType(t, &api.ValidationError{}, err)
}

func TestChoreService_UndoLastChoreExecution_RestoresSuccessorRotation(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()
	member1 := uuid.New()
	member2 := uuid.New()
	finishedID := uuid.New()
	pendingID := uuid.New()
	stateID := uuid.New()
	completedAt := time.Now().UTC()

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)
	hub, events := recordEvents(t)
	svc.SetHub(hub)

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("ListAssignments", ctx, choreID, 100, 0).Return([]models.ChoreAssignment{
		{
			ID:          finishedID,
			ChoreID:     choreID,
			UserID:      member1,
			Status:      "completed",
			AssignedAt:  completedAt.Add(-time.Hour),
			CompletedAt: &completedAt,
		},
	}, nil)
	choreRepo.On("GetPendingAssignmentByChore", ctx, choreID).Return(&models.ChoreAssignment{
		ID:         pendingID,
		ChoreID:    choreID,
		UserID:     member2,
		Status:     "pending",
		AssignedAt: completedAt,
	}, nil)
	choreRepo.On("DeleteAssignment", ctx, pendingID).Return(nil)
	choreRepo.On("UpdateAssignment", ctx, mock.MatchedBy(func(a *models.ChoreAssignment) bool {
		return a.ID == finishedID && a.Status == "pending" && a.CompletedAt == nil
	})).Return(nil)
	choreRepo.On("GetRotationState", ctx, choreID).Return(&models.ChoreRotationState{
		ID:           stateID,
		ChoreID:      choreID,
		MemberOrder:  []uuid.UUID{member1, member2},
		CurrentIndex: 0,
	}, nil)
	choreRepo.On("UpdateRotationState", ctx, mock.MatchedBy(func(state *models.ChoreRotationState) bool {
		return state.ID == stateID && state.CurrentIndex == 1
	})).Return(nil)

	err := svc.UndoLastChoreExecution(ctx, user, choreID)
	require.NoError(t, err)
	assert.Equal(t, []recordedEvent{{
		Type: "chore:rescheduled", GroupID: groupID.String(),
		Payload: map[string]string{"chore_id": choreID.String()},
	}}, events())
}

func TestChoreService_RebuildMemberOrdersForGroup(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	choreID := uuid.New()
	member1 := uuid.New()
	member2 := uuid.New()

	t.Run("success", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: member1}, {UserID: member2},
		}, nil)
		choreRepo.On("ListChoresByGroup", ctx, groupID, rebuildChorePageSize, 0).Return([]models.Chore{{ID: choreID}, {ID: uuid.New()}}, nil)
		choreRepo.On("GetRotationStatesByChoreIDs", ctx, mock.MatchedBy(func(ids []uuid.UUID) bool {
			return len(ids) == 2 && ids[0] == choreID
		})).Return([]models.ChoreRotationState{{
			ID: uuid.New(), ChoreID: choreID, MemberOrder: []uuid.UUID{member1}, CurrentIndex: 0,
		}}, nil).Once()
		choreRepo.On("BulkUpdateRotationStates", ctx, mock.MatchedBy(func(states []models.ChoreRotationState) bool {
			// member1 held the only turn, so the newcomer is next.
			return len(states) == 1 && states[0].ChoreID == choreID &&
				assert.ObjectsAreEqual([]uuid.UUID{member1, member2}, states[0].MemberOrder) &&
				states[0].CurrentIndex == 1
		})).Return(nil)

		err := svc.RebuildMemberOrdersForGroup(ctx, groupID)
		require.NoError(t, err)
		choreRepo.AssertNotCalled(t, "GetRotationState", mock.Anything, mock.Anything)
		choreRepo.AssertExpectations(t)
	})

	t.Run("no rotation state skips", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{UserID: member1}}, nil)
		choreRepo.On("ListChoresByGroup", ctx, groupID, rebuildChorePageSize, 0).Return([]models.Chore{{ID: choreID}}, nil)
		choreRepo.On("GetRotationStatesByChoreIDs", ctx, []uuid.UUID{choreID}).Return([]models.ChoreRotationState{}, nil)

		err := svc.RebuildMemberOrdersForGroup(ctx, groupID)
		require.NoError(t, err)
		choreRepo.AssertNotCalled(t, "BulkUpdateRotationStates", mock.Anything, mock.Anything)
	})

	t.Run("unchanged rotations are not rewritten", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: member1}, {UserID: member2},
		}, nil)
		choreRepo.On("ListChoresByGroup", ctx, groupID, rebuildChorePageSize, 0).Return([]models.Chore{{ID: choreID}}, nil)
		choreRepo.On("GetRotationStatesByChoreIDs", ctx, []uuid.UUID{choreID}).Return([]models.ChoreRotationState{{
			ID: uuid.New(), ChoreID: choreID, MemberOrder: []uuid.UUID{member2, member1}, CurrentIndex: 1,
		}}, nil)

		err := svc.RebuildMemberOrdersForGroup(ctx, groupID)
		require.NoError(t, err)
		choreRepo.AssertNotCalled(t, "BulkUpdateRotationStates", mock.Anything, mock.Anything)
	})

	t.Run("chore limited to named members does not admit newcomers", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)
		newcomer := uuid.New()
		limitedID := uuid.New()

		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: member1}, {UserID: member2}, {UserID: newcomer},
		}, nil)
		choreRepo.On("ListChoresByGroup", ctx, groupID, rebuildChorePageSize, 0).Return([]models.Chore{
			{ID: choreID},
			{ID: limitedID, AssignmentConfig: []uuid.UUID{member1, member2}},
		}, nil)
		choreRepo.On("GetRotationStatesByChoreIDs", ctx, []uuid.UUID{choreID, limitedID}).Return([]models.ChoreRotationState{
			{ID: uuid.New(), ChoreID: choreID, MemberOrder: []uuid.UUID{member1, member2}, CurrentIndex: 1},
			{ID: uuid.New(), ChoreID: limitedID, MemberOrder: []uuid.UUID{member1, member2}, CurrentIndex: 1},
		}, nil)
		choreRepo.On("BulkUpdateRotationStates", ctx, mock.MatchedBy(func(states []models.ChoreRotationState) bool {
			return len(states) == 1 && states[0].ChoreID == choreID &&
				assert.ObjectsAreEqual([]uuid.UUID{member1, member2, newcomer}, states[0].MemberOrder) &&
				states[0].CurrentIndex == 1
		})).Return(nil)

		err := svc.RebuildMemberOrdersForGroup(ctx, groupID)
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})

	t.Run("reads every page of chores", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		fullPage := make([]models.Chore, rebuildChorePageSize)
		for i := range fullPage {
			fullPage[i] = models.Chore{ID: uuid.New()}
		}
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{UserID: member1}}, nil)
		choreRepo.On("ListChoresByGroup", ctx, groupID, rebuildChorePageSize, 0).Return(fullPage, nil)
		choreRepo.On("ListChoresByGroup", ctx, groupID, rebuildChorePageSize, rebuildChorePageSize).Return([]models.Chore{{ID: choreID}}, nil)
		choreRepo.On("GetRotationStatesByChoreIDs", ctx, mock.MatchedBy(func(ids []uuid.UUID) bool {
			return len(ids) == rebuildChorePageSize+1 && ids[rebuildChorePageSize] == choreID
		})).Return([]models.ChoreRotationState{}, nil)

		err := svc.RebuildMemberOrdersForGroup(ctx, groupID)
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})
}

func TestReconcileMemberOrder(t *testing.T) {
	a, b, c, d := uuid.New(), uuid.New(), uuid.New(), uuid.New()

	tests := []struct {
		name         string
		order        []uuid.UUID
		currentIndex int
		eligible     []uuid.UUID
		wantOrder    []uuid.UUID
		wantIndex    int
	}{
		{
			name:  "newcomer joins the end and whoever was next stays next",
			order: []uuid.UUID{a, b}, currentIndex: 0, eligible: []uuid.UUID{a, b, c},
			wantOrder: []uuid.UUID{a, b, c}, wantIndex: 0,
		},
		{
			name:  "newcomer slots in after the person due next",
			order: []uuid.UUID{a, b}, currentIndex: 1, eligible: []uuid.UUID{c, b, a},
			wantOrder: []uuid.UUID{a, b, c}, wantIndex: 1,
		},
		{
			name:  "rotation of one hands the next turn to the newcomer",
			order: []uuid.UUID{a}, currentIndex: 0, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 1,
		},
		{
			name:  "hand-ordered rotation keeps its order",
			order: []uuid.UUID{c, a, b}, currentIndex: 2, eligible: []uuid.UUID{a, b, c, d},
			wantOrder: []uuid.UUID{c, a, b, d}, wantIndex: 2,
		},
		{
			name:  "member who left drops out and the next person keeps their turn",
			order: []uuid.UUID{a, b, c}, currentIndex: 2, eligible: []uuid.UUID{b, c},
			wantOrder: []uuid.UUID{b, c}, wantIndex: 1,
		},
		{
			name:  "when the person due next left, the turn passes to whoever followed them",
			order: []uuid.UUID{a, b, c}, currentIndex: 1, eligible: []uuid.UUID{a, c},
			wantOrder: []uuid.UUID{a, c}, wantIndex: 1,
		},
		{
			name:  "turn wraps to the start when the last member left",
			order: []uuid.UUID{a, b, c}, currentIndex: 2, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
		{
			name:  "everyone left",
			order: []uuid.UUID{a, b}, currentIndex: 1, eligible: nil,
			wantOrder: []uuid.UUID{}, wantIndex: 0,
		},
		{
			name:  "empty rotation fills from the eligible members",
			order: []uuid.UUID{}, currentIndex: 0, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
		{
			name:  "out-of-range index is repaired",
			order: []uuid.UUID{a, b}, currentIndex: 7, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
		{
			name:  "duplicate entries collapse",
			order: []uuid.UUID{a, b, a}, currentIndex: 2, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			order, index := reconcileMemberOrder(tt.order, tt.currentIndex, tt.eligible)
			assert.Equal(t, tt.wantOrder, order)
			assert.Equal(t, tt.wantIndex, index)
		})
	}
}

func ptrTime(t time.Time) *time.Time {
	return &t
}

func TestChoreService_DeleteChore(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()

	t.Run("member deletes", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		choreRepo.On("DeleteChore", ctx, choreID).Return(nil)

		require.NoError(t, svc.DeleteChore(ctx, user, choreID))
		choreRepo.AssertCalled(t, "DeleteChore", ctx, choreID)
	})

	t.Run("not a member", func(t *testing.T) {
		choreRepo := new(mocks.MockChoreRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewChoreService(choreRepo, groupRepo, nil)

		choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(nil, pgx.ErrNoRows)

		err := svc.DeleteChore(ctx, user, choreID)
		require.Error(t, err)
		assert.ErrorIs(t, err, api.ErrPermissionDenied)
		choreRepo.AssertNotCalled(t, "DeleteChore", ctx, choreID)
	})
}

func TestChoreService_UpdateChore_MemberMayEdit(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	choreID := uuid.New()
	groupID := uuid.New()

	choreRepo := new(mocks.MockChoreRepo)
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, nil)

	choreRepo.On("GetChoreByID", ctx, choreID).Return(&models.Chore{ID: choreID, GroupID: groupID, Name: "Old"}, nil)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("UpdateChore", ctx, mock.AnythingOfType("*models.Chore")).Return(nil)

	updated, err := svc.UpdateChore(ctx, user, &models.Chore{ID: choreID, Name: "New"})
	require.NoError(t, err)
	assert.Equal(t, "New", updated.Name)
}

// Housemates' open apps hear that someone is away, and that they are back, as
// they hear of a last day.
func TestChoreService_TimeAwayIsAnnounced(t *testing.T) {
	ctx := context.Background()
	user := &models.User{ID: uuid.New(), IsActive: true, IsVerified: true}
	groupID := uuid.New()
	choreRepo, groupRepo := new(mocks.MockChoreRepo), new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, new(mocks.MockListRepo))
	hub, events := recordEvents(t)
	svc.SetHub(hub)
	groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("SetMemberAway", ctx, groupID, user.ID, mock.Anything, mock.Anything).Return(nil)
	choreRepo.On("ClearMemberAway", ctx, groupID, user.ID, mock.Anything).Return(nil)
	choreRepo.On("ListPendingTurnsOf", ctx, groupID, user.ID).Return(nil, nil)

	tomorrow := time.Now().UTC().AddDate(0, 0, 1).Format(time.DateOnly)
	_, err := svc.SetAway(ctx, user, groupID, tomorrow, tomorrow)
	require.NoError(t, err)
	require.NoError(t, svc.ClearAway(ctx, user, groupID))
	got := events()
	require.Equal(t, []string{"member:stay_changed", "chore:updated", "member:stay_changed", "chore:updated"}, eventTypes(got))
	assert.Equal(t, user.ID.String(), got[0].Payload["user_id"])
}

// A chore that is nobody's in particular: whoever does it, housemates' open
// apps must hear of it like of any other.
func TestChoreService_DoingAChoreOfNobodyIsAnnounced(t *testing.T) {
	ctx := context.Background()
	user := &models.User{ID: uuid.New(), IsActive: true, IsVerified: true}
	chore := &models.Chore{ID: uuid.New(), GroupID: uuid.New(), AssignmentType: "no-assignment", Frequency: "weekly"}
	choreRepo, groupRepo := new(mocks.MockChoreRepo), new(mocks.MockGroupRepo)
	svc := NewChoreService(choreRepo, groupRepo, new(mocks.MockListRepo))
	hub, events := recordEvents(t)
	svc.SetHub(hub)
	groupRepo.On("GetMembership", ctx, chore.GroupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
	choreRepo.On("GetChoreByID", ctx, chore.ID).Return(chore, nil)
	choreRepo.On("GetPendingAssignmentByChore", ctx, chore.ID).Return(nil, pgx.ErrNoRows)
	choreRepo.On("CreateAssignment", ctx, mock.Anything).Return(nil)
	choreRepo.On("CreateCompletion", ctx, mock.Anything).Return(nil)

	require.NoError(t, svc.CompleteChore(ctx, user, chore.ID, nil))
	require.Equal(t, []string{"chore:completed"}, eventTypes(events()))
}
