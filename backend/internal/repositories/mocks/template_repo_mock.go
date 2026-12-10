package mocks

import (
	"context"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/stretchr/testify/mock"
)

// MockTemplateRepo is a mock implementation of repositories.TemplateRepo.
type MockTemplateRepo struct {
	mock.Mock
}

func (m *MockTemplateRepo) CreateChoreTemplate(ctx context.Context, ct *models.ChoreTemplate) error {
	args := m.Called(ctx, ct)
	return args.Error(0)
}

func (m *MockTemplateRepo) GetChoreTemplateByID(ctx context.Context, id uuid.UUID) (*models.ChoreTemplate, error) {
	args := m.Called(ctx, id)
	if ct := args.Get(0); ct != nil {
		return ct.(*models.ChoreTemplate), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockTemplateRepo) ListChoreTemplates(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.ChoreTemplate, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if ct := args.Get(0); ct != nil {
		return ct.([]models.ChoreTemplate), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockTemplateRepo) UpdateChoreTemplate(ctx context.Context, ct *models.ChoreTemplate) error {
	args := m.Called(ctx, ct)
	return args.Error(0)
}

func (m *MockTemplateRepo) DeleteChoreTemplate(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}
