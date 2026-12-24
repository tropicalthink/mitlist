package services

import (
	"context"
	"math"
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

func newActiveUser(id uuid.UUID) *models.User {
	return &models.User{ID: id, IsActive: true, IsVerified: true}
}

func TestPinwallService_CreatePost(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	user := newActiveUser(userID)

	t.Run("success", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("CreatePost", mock.Anything, &models.PinwallPost{
			GroupID: groupID,
			UserID:  userID,
			Content: "Hello household!",
		}).Return(nil)

		post, err := svc.CreatePost(ctx, user, groupID, "Hello household!", "", nil, nil)
		require.NoError(t, err)
		require.NotNil(t, post)
		assert.Equal(t, "Hello household!", post.Content)
		assert.Equal(t, groupID, post.GroupID)
		assert.Equal(t, userID, post.UserID)
	})

	t.Run("inactive user is rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		inactiveUser := &models.User{ID: userID, IsActive: false, IsVerified: true}
		_, err := svc.CreatePost(ctx, inactiveUser, groupID, "Hi", "", nil, nil)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})

	t.Run("unverified user is rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		unverifiedUser := &models.User{ID: userID, IsActive: true, IsVerified: false}
		_, err := svc.CreatePost(ctx, unverifiedUser, groupID, "Hi", "", nil, nil)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})

	t.Run("non-member is rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.CreatePost(ctx, user, groupID, "Hi", "", nil, nil)
		require.Error(t, err)
	})

	// A note can be just a photo: its photos attach after it exists.
	t.Run("a note with no text is kept", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("CreatePost", mock.Anything, mock.MatchedBy(func(p *models.PinwallPost) bool { return p.Content == "" })).Return(nil)

		_, err := svc.CreatePost(ctx, user, groupID, "   ", "", nil, nil)
		require.NoError(t, err)
	})
}

func TestPinwallService_ListPosts(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	user := newActiveUser(userID)

	t.Run("success returns posts", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		posts := []models.PinwallPost{
			{ID: uuid.New(), GroupID: groupID, UserID: userID, Content: "Post A"},
			{ID: uuid.New(), GroupID: groupID, UserID: userID, Content: "Post B"},
		}
		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("ListPostsByGroup", mock.Anything, groupID, 20, 0).Return(posts, nil)

		result, err := svc.ListPosts(ctx, user, groupID, 20, 0)
		require.NoError(t, err)
		assert.Len(t, result, 2)
		assert.Equal(t, "Post A", result[0].Content)
	})

	t.Run("non-member denied", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.ListPosts(ctx, user, groupID, 20, 0)
		require.Error(t, err)
	})
}

func TestPinwallService_DeletePost(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	postID := uuid.New()
	user := newActiveUser(userID)

	t.Run("success", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID}, nil)
		pinwallRepo.On("DeletePost", mock.Anything, postID).Return(nil, nil)

		err := svc.DeletePost(ctx, user, groupID, postID)
		require.NoError(t, err)
	})

	t.Run("post not found", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(nil, pgx.ErrNoRows)

		err := svc.DeletePost(ctx, user, groupID, postID)
		require.Error(t, err)
		var nfe *api.NotFoundError
		assert.ErrorAs(t, err, &nfe)
	})

	t.Run("post from different group rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		otherGroupID := uuid.New()
		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: otherGroupID}, nil)

		err := svc.DeletePost(ctx, user, groupID, postID)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})
}

func TestPinwallService_UpdatePostPosition(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	postID := uuid.New()
	user := newActiveUser(userID)

	t.Run("success returns positioned post", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID}, nil)
		pinwallRepo.On("UpdatePostPosition", mock.Anything, postID, 120.5, 340.0).Return(nil)

		post, err := svc.UpdatePostPosition(ctx, user, groupID, postID, 120.5, 340.0)
		require.NoError(t, err)
		require.NotNil(t, post)
		require.NotNil(t, post.PosX)
		require.NotNil(t, post.PosY)
		assert.Equal(t, 120.5, *post.PosX)
		assert.Equal(t, 340.0, *post.PosY)
	})

	// Open boards name who moved the note as it glides there (plan 072).
	t.Run("the move event names who moved it", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)
		hub, events := recordEvents(t)
		svc.SetHub(hub)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID}, nil)
		pinwallRepo.On("UpdatePostPosition", mock.Anything, postID, 10.0, 20.0).Return(nil)

		_, err := svc.UpdatePostPosition(ctx, user, groupID, postID, 10, 20)
		require.NoError(t, err)
		require.Eventually(t, func() bool { return len(events()) == 1 }, time.Second, 5*time.Millisecond)
		got := events()[0]
		assert.Equal(t, "pinwall:post_moved", got.Type)
		assert.Equal(t, map[string]string{"post_id": postID.String(), "user_id": userID.String()}, got.Payload)
	})

	t.Run("non-finite coordinate rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)

		_, err := svc.UpdatePostPosition(ctx, user, groupID, postID, math.Inf(1), 0)
		require.Error(t, err)
		var ve *api.ValidationError
		assert.ErrorAs(t, err, &ve)
	})

	t.Run("negative coordinate rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)

		_, err := svc.UpdatePostPosition(ctx, user, groupID, postID, -5, 10)
		require.Error(t, err)
		var ve *api.ValidationError
		assert.ErrorAs(t, err, &ve)
	})

	t.Run("post from different group rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		otherGroupID := uuid.New()
		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: otherGroupID}, nil)

		_, err := svc.UpdatePostPosition(ctx, user, groupID, postID, 10, 10)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})

	t.Run("non-member rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.UpdatePostPosition(ctx, user, groupID, postID, 10, 10)
		require.Error(t, err)
	})
}

func TestPinwallService_UpdatePost(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	postID := uuid.New()
	user := newActiveUser(userID)

	t.Run("success updates content, color and size", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID, Content: "old"}, nil)
		pinwallRepo.On("UpdatePost", mock.Anything, postID, "new text", strPtr("mint"), strPtr("large"), (*models.PinwallReminderEdit)(nil)).Return(nil)

		post, err := svc.UpdatePost(ctx, user, groupID, postID, strPtr("  new text  "), strPtr("mint"), strPtr("large"), nil)
		require.NoError(t, err)
		require.NotNil(t, post)
		assert.Equal(t, "new text", post.Content)
		require.NotNil(t, post.Color)
		assert.Equal(t, "mint", *post.Color)
		require.NotNil(t, post.Size)
		assert.Equal(t, "large", *post.Size)
	})

	t.Run("nil fields leave existing values unchanged", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		existingColor := "sky"
		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID, Content: "keep me", Color: &existingColor}, nil)
		pinwallRepo.On("UpdatePost", mock.Anything, postID, "keep me", &existingColor, (*string)(nil), (*models.PinwallReminderEdit)(nil)).Return(nil)

		post, err := svc.UpdatePost(ctx, user, groupID, postID, nil, nil, strPtr(""), nil)
		require.NoError(t, err)
		assert.Equal(t, "keep me", post.Content)
		require.NotNil(t, post.Color)
		assert.Equal(t, "sky", *post.Color)
		assert.Nil(t, post.Size)
	})

	t.Run("empty string clears color", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		existingColor := "blush"
		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID, Content: "note", Color: &existingColor}, nil)
		pinwallRepo.On("UpdatePost", mock.Anything, postID, "note", (*string)(nil), (*string)(nil), (*models.PinwallReminderEdit)(nil)).Return(nil)

		post, err := svc.UpdatePost(ctx, user, groupID, postID, nil, strPtr(""), nil, nil)
		require.NoError(t, err)
		assert.Nil(t, post.Color)
	})

	// A photo note's words can be removed, leaving the photo.
	t.Run("blank content clears the text", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID, Content: "old"}, nil)
		pinwallRepo.On("UpdatePost", mock.Anything, postID, "", (*string)(nil), (*string)(nil), (*models.PinwallReminderEdit)(nil)).Return(nil)

		post, err := svc.UpdatePost(ctx, user, groupID, postID, strPtr("   "), nil, nil, nil)
		require.NoError(t, err)
		assert.Equal(t, "", post.Content)
	})

	t.Run("unknown color rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID, Content: "old"}, nil)

		_, err := svc.UpdatePost(ctx, user, groupID, postID, nil, strPtr("chartreuse"), nil, nil)
		require.Error(t, err)
		var ve *api.ValidationError
		assert.ErrorAs(t, err, &ve)
	})

	t.Run("unknown size rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: groupID, Content: "old"}, nil)

		_, err := svc.UpdatePost(ctx, user, groupID, postID, nil, nil, strPtr("huge"), nil)
		require.Error(t, err)
		var ve *api.ValidationError
		assert.ErrorAs(t, err, &ve)
	})

	t.Run("post from different group rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		otherGroupID := uuid.New()
		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		pinwallRepo.On("GetPostByID", mock.Anything, postID).Return(&models.PinwallPost{ID: postID, GroupID: otherGroupID, Content: "old"}, nil)

		_, err := svc.UpdatePost(ctx, user, groupID, postID, strPtr("new"), nil, nil, nil)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})

	t.Run("non-member rejected", func(t *testing.T) {
		pinwallRepo := new(mocks.MockPinwallRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewPinwallService(pinwallRepo, groupRepo)

		groupRepo.On("GetMembership", mock.Anything, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.UpdatePost(ctx, user, groupID, postID, strPtr("new"), nil, nil, nil)
		require.Error(t, err)
	})
}
