package mocks

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/stretchr/testify/mock"
)

// MockUserRepo is a mock implementation of repositories.UserRepo.
type MockUserRepo struct {
	mock.Mock
}

func (m *MockUserRepo) Create(ctx context.Context, user *models.User) error {
	args := m.Called(ctx, user)
	return args.Error(0)
}

func (m *MockUserRepo) GetByID(ctx context.Context, id uuid.UUID) (*models.User, error) {
	args := m.Called(ctx, id)
	if u := args.Get(0); u != nil {
		return u.(*models.User), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockUserRepo) GetByAccessToken(ctx context.Context, id uuid.UUID, jti string, issuedAt time.Time) (*models.User, bool, error) {
	args := m.Called(ctx, id, jti, issuedAt)
	if u := args.Get(0); u != nil {
		return u.(*models.User), args.Bool(1), args.Error(2)
	}
	return nil, args.Bool(1), args.Error(2)
}

func (m *MockUserRepo) ProvesAccess(uuid.UUID, string, time.Time) trip.Statement {
	return trip.Statement{}
}

// UpdateProfile is an expected Update, and SetLanguage and SetTimeZone where
// they are said.
func (m *MockUserRepo) UpdateProfile(ctx context.Context, user *models.User, with repositories.ProfileEdit) error {
	if err := m.Update(ctx, user); err != nil {
		return err
	}
	if with.Language {
		if err := m.SetLanguage(ctx, user.ID, user.Language); err != nil {
			return err
		}
	}
	if with.TimeZone != nil {
		return m.SetTimeZone(ctx, user.ID, *with.TimeZone)
	}
	return nil
}

// CreateGuest is an expected Create, and SetLanguage and SetTimeZone where the
// guest has them.
func (m *MockUserRepo) CreateGuest(ctx context.Context, user *models.User, timeZone string, _ ...trip.Statement) error {
	if err := m.Create(ctx, user); err != nil {
		return err
	}
	if user.Language != nil {
		if err := m.SetLanguage(ctx, user.ID, user.Language); err != nil {
			return err
		}
	}
	if timeZone != "" {
		return m.SetTimeZone(ctx, user.ID, timeZone)
	}
	return nil
}

func (m *MockUserRepo) GetByEmail(ctx context.Context, email string) (*models.User, error) {
	args := m.Called(ctx, email)
	if u := args.Get(0); u != nil {
		return u.(*models.User), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockUserRepo) GetByOAuth(ctx context.Context, provider, providerUserID string) (*models.User, error) {
	args := m.Called(ctx, provider, providerUserID)
	if u := args.Get(0); u != nil {
		return u.(*models.User), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockUserRepo) Update(ctx context.Context, user *models.User) error {
	args := m.Called(ctx, user)
	return args.Error(0)
}

func (m *MockUserRepo) SoftDelete(ctx context.Context, id uuid.UUID) ([]repositories.EndedMembership, error) {
	args := m.Called(ctx, id)
	left, _ := args.Get(0).([]repositories.EndedMembership)
	return left, args.Error(1)
}

func (m *MockUserRepo) TouchGuestActivity(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockUserRepo) HouseholdIDs(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error) {
	args := m.Called(ctx, id)
	ids, _ := args.Get(0).([]uuid.UUID)
	return ids, args.Error(1)
}

func (m *MockUserRepo) SetTimeZone(ctx context.Context, id uuid.UUID, zone string) error {
	args := m.Called(ctx, id, zone)
	return args.Error(0)
}

func (m *MockUserRepo) SetLanguage(ctx context.Context, id uuid.UUID, language *string) error {
	args := m.Called(ctx, id, language)
	return args.Error(0)
}

func (m *MockUserRepo) TouchActivity(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockUserRepo) ReactivateGuest(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockUserRepo) List(ctx context.Context, limit, offset int) ([]models.User, error) {
	args := m.Called(ctx, limit, offset)
	if u := args.Get(0); u != nil {
		return u.([]models.User), args.Error(1)
	}
	return nil, args.Error(1)
}
