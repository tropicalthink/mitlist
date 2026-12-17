package mocks

import (
	"context"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/stretchr/testify/mock"
)

// MockActivityRepo is a mock implementation of repositories.ActivityRepo.
type MockActivityRepo struct {
	mock.Mock
}

func (m *MockActivityRepo) ListActivity(ctx context.Context, groupID uuid.UUID, q models.ActivityQuery) ([]models.ActivityEvent, error) {
	args := m.Called(ctx, groupID, q)
	if a := args.Get(0); a != nil {
		return a.([]models.ActivityEvent), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockActivityRepo) RecordChoreTurnChange(ctx context.Context, c models.ChoreTurnChange) error {
	return m.Called(ctx, c).Error(0)
}

func (m *MockActivityRepo) CountWeeklyActivity(ctx context.Context, groupID uuid.UUID) (map[string]int, error) {
	args := m.Called(ctx, groupID)
	if a := args.Get(0); a != nil {
		return a.(map[string]int), args.Error(1)
	}
	return nil, args.Error(1)
}
