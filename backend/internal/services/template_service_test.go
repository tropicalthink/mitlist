package services

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

func TestTemplateService_CreateChoreTemplate(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		templateRepo := new(mocks.MockTemplateRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewTemplateService(templateRepo, groupRepo)

		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		templateRepo.On("CreateChoreTemplate", ctx, mock.AnythingOfType("*models.ChoreTemplate")).Return(nil)

		ct := &models.ChoreTemplate{GroupID: groupID, Name: "CT"}
		err := svc.CreateChoreTemplate(ctx, user, ct)
		require.NoError(t, err)
	})
}

func TestTemplateService_GetChoreTemplate(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	templateID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		templateRepo := new(mocks.MockTemplateRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewTemplateService(templateRepo, groupRepo)

		templateRepo.On("GetChoreTemplateByID", ctx, templateID).Return(&models.ChoreTemplate{ID: templateID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)

		ct, err := svc.GetChoreTemplate(ctx, user, templateID)
		require.NoError(t, err)
		assert.Equal(t, templateID, ct.ID)
	})
}

func TestTemplateService_UpdateChoreTemplate(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	templateID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		templateRepo := new(mocks.MockTemplateRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewTemplateService(templateRepo, groupRepo)

		templateRepo.On("GetChoreTemplateByID", ctx, templateID).Return(&models.ChoreTemplate{ID: templateID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		templateRepo.On("UpdateChoreTemplate", ctx, mock.AnythingOfType("*models.ChoreTemplate")).Return(nil)

		name := "Updated"
		updated, err := svc.UpdateChoreTemplate(ctx, user, templateID, ChoreTemplatePatch{Name: &name})
		require.NoError(t, err)
		assert.Equal(t, "Updated", updated.Name)
	})
}

func TestTemplateService_DeleteChoreTemplate(t *testing.T) {
	ctx := context.Background()
	user := validUser()
	templateID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		templateRepo := new(mocks.MockTemplateRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewTemplateService(templateRepo, groupRepo)

		templateRepo.On("GetChoreTemplateByID", ctx, templateID).Return(&models.ChoreTemplate{ID: templateID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, user.ID).Return(&models.GroupMembership{Role: "member"}, nil)
		templateRepo.On("DeleteChoreTemplate", ctx, templateID).Return(nil)

		err := svc.DeleteChoreTemplate(ctx, user, templateID)
		require.NoError(t, err)
	})
}
