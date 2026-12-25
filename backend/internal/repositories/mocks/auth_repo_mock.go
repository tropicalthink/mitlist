package mocks

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/stretchr/testify/mock"
)

// MockAuthRepo is a mock implementation of repositories.AuthRepo.
type MockAuthRepo struct {
	mock.Mock
}

func (m *MockAuthRepo) CreateUnprovenUser(ctx context.Context, user *models.User) error {
	args := m.Called(ctx, user)
	return args.Error(0)
}

func (m *MockAuthRepo) UpgradeGuestUnproven(ctx context.Context, guestID uuid.UUID, email, passwordHash, firstName, lastName string) (*models.User, error) {
	args := m.Called(ctx, guestID, email, passwordHash, firstName, lastName)
	if args.Get(0) == nil {
		return nil, args.Error(1)
	}
	return args.Get(0).(*models.User), args.Error(1)
}

func (m *MockAuthRepo) IsEmailUnproven(ctx context.Context, userID uuid.UUID) (bool, error) {
	args := m.Called(ctx, userID)
	return args.Bool(0), args.Error(1)
}

func (m *MockAuthRepo) CreateEmailClaim(ctx context.Context, claim *models.EmailClaim, tokenHash string, expiresAt time.Time) error {
	args := m.Called(ctx, claim, tokenHash, expiresAt)
	return args.Error(0)
}

func (m *MockAuthRepo) RenewEmailClaim(ctx context.Context, claimID uuid.UUID, email, tokenHash string, expiresAt time.Time) (bool, error) {
	args := m.Called(ctx, claimID, email, tokenHash, expiresAt)
	return args.Bool(0), args.Error(1)
}

func (m *MockAuthRepo) PendingClaims(ctx context.Context, email string) ([]models.EmailClaim, error) {
	args := m.Called(ctx, email)
	claims, _ := args.Get(0).([]models.EmailClaim)
	return claims, args.Error(1)
}

func (m *MockAuthRepo) ConsumeEmailVerification(ctx context.Context, tokenHash string, claimID uuid.UUID) (uuid.UUID, error) {
	args := m.Called(ctx, tokenHash, claimID)
	return args.Get(0).(uuid.UUID), args.Error(1)
}

func (m *MockAuthRepo) ReserveLoginAttempt(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error) {
	args := m.Called(ctx, identifier, limit, window)
	return args.Bool(0), args.Error(1)
}

// ReserveLoginAttempts spends one limit after the other, each an expected
// ReserveLoginAttempt.
func (m *MockAuthRepo) ReserveLoginAttempts(ctx context.Context, limits ...repositories.LoginLimit) (bool, error) {
	for _, l := range limits {
		if allowed, err := m.ReserveLoginAttempt(ctx, l.Identifier, l.Limit, l.Window); err != nil || !allowed {
			return false, err
		}
	}
	return true, nil
}

func (m *MockAuthRepo) ClearLoginAttempts(ctx context.Context, identifiers ...string) error {
	for _, identifier := range identifiers {
		if err := m.Called(ctx, identifier).Error(0); err != nil {
			return err
		}
	}
	return nil
}

func (m *MockAuthRepo) CreateOAuthHandoff(ctx context.Context, codeHash string, userID uuid.UUID, expiresAt time.Time) error {
	args := m.Called(ctx, codeHash, userID, expiresAt)
	return args.Error(0)
}

func (m *MockAuthRepo) ConsumeOAuthHandoff(ctx context.Context, codeHash string) (uuid.UUID, error) {
	args := m.Called(ctx, codeHash)
	return args.Get(0).(uuid.UUID), args.Error(1)
}

func (m *MockAuthRepo) CreateOAuthAccount(ctx context.Context, account *models.OAuthAccount) error {
	args := m.Called(ctx, account)
	return args.Error(0)
}

func (m *MockAuthRepo) GetOAuthByProviderID(ctx context.Context, provider, providerUserID string) (*models.OAuthAccount, error) {
	args := m.Called(ctx, provider, providerUserID)
	if a := args.Get(0); a != nil {
		return a.(*models.OAuthAccount), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) CreatePasswordResetToken(ctx context.Context, token *models.PasswordResetToken) error {
	args := m.Called(ctx, token)
	return args.Error(0)
}

func (m *MockAuthRepo) GetPasswordResetToken(ctx context.Context, token string) (*models.PasswordResetToken, error) {
	args := m.Called(ctx, token)
	if t := args.Get(0); t != nil {
		return t.(*models.PasswordResetToken), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) ConsumeToken(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockAuthRepo) ConsumePasswordReset(ctx context.Context, tokenHash, passwordHash string) (uuid.UUID, error) {
	args := m.Called(ctx, tokenHash, passwordHash)
	return args.Get(0).(uuid.UUID), args.Error(1)
}

func (m *MockAuthRepo) UpdatePasswordAndRevokeSessions(ctx context.Context, userID uuid.UUID, passwordHash string) error {
	args := m.Called(ctx, userID, passwordHash)
	return args.Error(0)
}

func (m *MockAuthRepo) CreatePushSubscription(ctx context.Context, sub *models.PushSubscription) error {
	args := m.Called(ctx, sub)
	return args.Error(0)
}

func (m *MockAuthRepo) ListPushSubscriptionsByUser(ctx context.Context, userID uuid.UUID) ([]models.PushSubscription, error) {
	args := m.Called(ctx, userID)
	if s := args.Get(0); s != nil {
		return s.([]models.PushSubscription), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) ListPushSubscriptionsByUserIDs(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID][]models.PushSubscription, error) {
	args := m.Called(ctx, userIDs)
	if s := args.Get(0); s != nil {
		return s.(map[uuid.UUID][]models.PushSubscription), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) DeletePushSubscription(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockAuthRepo) SaveDeviceToken(ctx context.Context, userID uuid.UUID, platform, token string, relayKey []byte) (*models.DeviceToken, error) {
	args := m.Called(ctx, userID, platform, token, relayKey)
	if dt := args.Get(0); dt != nil {
		return dt.(*models.DeviceToken), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) ListDeviceTokensByUser(ctx context.Context, userID uuid.UUID) ([]models.DeviceToken, error) {
	args := m.Called(ctx, userID)
	if tokens := args.Get(0); tokens != nil {
		return tokens.([]models.DeviceToken), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) ListDeviceTokensByUserIDs(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID][]models.DeviceToken, error) {
	args := m.Called(ctx, userIDs)
	if tokens := args.Get(0); tokens != nil {
		return tokens.(map[uuid.UUID][]models.DeviceToken), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockAuthRepo) DeleteDeviceToken(ctx context.Context, userID, id uuid.UUID) error {
	args := m.Called(ctx, userID, id)
	return args.Error(0)
}
