package services

import (
	"context"
	"errors"
	"strings"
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

func TestUserService_Register(t *testing.T) {
	ctx := context.Background()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		jwtSvc := new(mocks.MockJWTService)
		passSvc := new(mocks.MockPasswordService)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, jwtSvc, passSvc, mailSvc)

		userRepo.On("GetByEmail", ctx, "new@example.com").Return(nil, errors.New("user not found"))
		passSvc.On("Hash", "Password123!").Return("hashed", nil)
		authRepo.On("ReserveLoginAttempt", ctx, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
		authRepo.On("CreateEmailClaim", mock.Anything, mock.MatchedBy(func(c *models.EmailClaim) bool {
			return c.Email == "new@example.com" && c.PasswordHash == "hashed" && c.FirstName == "New" && c.GuestID == nil
		}), mock.AnythingOfType("string"), mock.AnythingOfType("time.Time")).Return(nil)
		mailSvc.On("SendHTML", "new@example.com", "Verify your mitlist account", mock.AnythingOfType("string"), mock.AnythingOfType("string")).Return(nil)

		user, _, err := svc.Register(ctx, RegisterInput{Email: "new@example.com", Password: "Password123!", FirstName: "New", LastName: "User"})
		require.NoError(t, err)
		svc.Drain()
		assert.Nil(t, user, "no account exists until the code is proven")
		authRepo.AssertExpectations(t)
		mailSvc.AssertExpectations(t)
	})

	t.Run("no email provider creates a verified, unproven account and sends nothing", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, new(mocks.MockJWTService), passSvc, mailSvc)
		svc.SetEmailConfigured(false)

		userRepo.On("GetByEmail", ctx, "new@example.com").Return(nil, errors.New("user not found"))
		passSvc.On("Hash", "Password123!").Return("hashed", nil)
		authRepo.On("CreateUnprovenUser", ctx, mock.MatchedBy(func(u *models.User) bool {
			return u.IsVerified && u.IsActive && !u.IsGuest && u.Email == "new@example.com"
		})).Return(nil)

		user, _, err := svc.Register(ctx, RegisterInput{Email: "New@Example.com", Password: "Password123!", FirstName: "New"})
		require.NoError(t, err)
		assert.True(t, user.IsVerified)
		authRepo.AssertNotCalled(t, "CreateEmailClaim", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
		mailSvc.AssertNotCalled(t, "SendHTML", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
		authRepo.AssertExpectations(t)
	})

	t.Run("missing email or password", func(t *testing.T) {
		svc := NewUserService(nil, nil, nil, nil, nil)
		_, _, err := svc.Register(ctx, RegisterInput{Email: "", Password: ""})
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})

	t.Run("password too short", func(t *testing.T) {
		svc := NewUserService(nil, nil, nil, nil, nil)
		_, _, err := svc.Register(ctx, RegisterInput{Email: "a@b.com", Password: "123"})
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})

	t.Run("email already registered sends nothing and says nothing", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, nil, passSvc, mailSvc)

		existing := &models.User{Email: "existing@example.com", IsVerified: true}
		userRepo.On("GetByEmail", ctx, "existing@example.com").Return(existing, nil)
		authRepo.On("ReserveLoginAttempt", ctx, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
		passSvc.On("Hash", "Password123!").Return("hashed", nil)

		user, _, err := svc.Register(ctx, RegisterInput{Email: "existing@example.com", Password: "Password123!"})
		require.NoError(t, err)
		assert.Nil(t, user)
		svc.Drain()
		authRepo.AssertNotCalled(t, "CreateEmailClaim", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
		mailSvc.AssertNotCalled(t, "SendHTML", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
	})

	t.Run("email already registered without an email provider is a conflict", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		svc.SetEmailConfigured(false)

		existing := &models.User{Email: "existing@example.com", IsVerified: true}
		userRepo.On("GetByEmail", ctx, "existing@example.com").Return(existing, nil)

		_, _, err := svc.Register(ctx, RegisterInput{Email: "existing@example.com", Password: "Password123!"})
		require.Error(t, err)
		assert.IsType(t, &api.ConflictError{}, err)
	})
}

func TestUserService_Login(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		jwtSvc := new(mocks.MockJWTService)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, nil, jwtSvc, passSvc, nil)

		user := &models.User{ID: userID, Email: "test@example.com", PasswordHash: "hash", IsActive: true, IsVerified: true}
		userRepo.On("GetByEmail", ctx, "test@example.com").Return(user, nil)
		passSvc.On("Compare", "hash", "Password123!").Return(true)
		jwtSvc.On("GenerateTokenPair", userID.String(), []string{}).Return("access", "refresh", nil)

		u, access, refresh, err := svc.Login(ctx, "test@example.com", "Password123!", "203.0.113.1")
		require.NoError(t, err)
		assert.Equal(t, userID, u.ID)
		assert.Equal(t, "access", access)
		assert.Equal(t, "refresh", refresh)
	})

	t.Run("invalid credentials", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, nil, nil, passSvc, nil)

		userRepo.On("GetByEmail", ctx, "test@example.com").Return(nil, errors.New("user not found"))
		passSvc.On("Compare", dummyPasswordHash, "Password123!").Return(false)

		_, _, _, err := svc.Login(ctx, "test@example.com", "Password123!", "203.0.113.1")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
		assert.Equal(t, "invalid email or password", err.Error())
	})

	t.Run("wrong password", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, nil, nil, passSvc, nil)

		user := &models.User{ID: userID, Email: "test@example.com", PasswordHash: "hash", IsActive: true, IsVerified: true}
		userRepo.On("GetByEmail", ctx, "test@example.com").Return(user, nil)
		passSvc.On("Compare", "hash", "wrongpassword").Return(false)

		_, _, _, err := svc.Login(ctx, "test@example.com", "wrongpassword", "203.0.113.1")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
		assert.Equal(t, "invalid email or password", err.Error())
	})

	t.Run("inactive user", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, nil, nil, passSvc, nil)

		user := &models.User{ID: userID, Email: "test@example.com", PasswordHash: "hash", IsActive: false, IsVerified: true}
		userRepo.On("GetByEmail", ctx, "test@example.com").Return(user, nil)
		passSvc.On("Compare", "hash", "Password123!").Return(true)

		_, _, _, err := svc.Login(ctx, "test@example.com", "Password123!", "203.0.113.1")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
		assert.Equal(t, "account is inactive", err.Error())
	})

	t.Run("guessing spread over many clients meets the address cap", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		svc := NewUserService(userRepo, authRepo, nil, new(mocks.MockPasswordService), nil)

		authRepo.On("ReserveLoginAttempt", ctx, "login:test@example.com|198.51.100.7", 5, 5*time.Minute).Return(true, nil)
		authRepo.On("ReserveLoginAttempt", ctx, "login:test@example.com", 30, 15*time.Minute).Return(false, nil)

		_, _, _, err := svc.Login(ctx, "test@example.com", "Password123!", "198.51.100.7")
		require.Error(t, err)
		assert.Equal(t, "too many attempts, please wait and try again", err.Error())
		userRepo.AssertNotCalled(t, "GetByEmail", mock.Anything, mock.Anything)
	})

	t.Run("sign-up waiting for its code", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, authRepo, nil, passSvc, nil)

		authRepo.On("ReserveLoginAttempt", ctx, "login:test@example.com|203.0.113.1", 5, 5*time.Minute).Return(true, nil)
		authRepo.On("ReserveLoginAttempt", ctx, "login:test@example.com", 30, 15*time.Minute).Return(true, nil)
		userRepo.On("GetByEmail", ctx, "test@example.com").Return(nil, errors.New("user not found"))
		authRepo.On("PendingClaims", ctx, "test@example.com").Return([]models.EmailClaim{{ID: uuid.New(), PasswordHash: "other"}, {ID: uuid.New(), PasswordHash: "hash"}}, nil)
		passSvc.On("Compare", "other", "Password123!").Return(false)
		passSvc.On("Compare", "hash", "Password123!").Return(true)

		_, _, _, err := svc.Login(ctx, "test@example.com", "Password123!", "203.0.113.1")
		require.Error(t, err)
		// Actionable, not a plain validation failure: the client opens the
		// verification step on this.
		assert.IsType(t, &api.EmailUnverifiedError{}, err)
		assert.ErrorIs(t, err, api.ErrEmailUnverified)
		assert.Equal(t, "account is not verified", err.Error())
	})

}

func TestUserService_ReactivateGuestForRefresh(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("locked guest", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		userRepo.On("GetByID", ctx, userID).Return(&models.User{ID: userID, IsGuest: true, IsActive: false}, nil)
		userRepo.On("ReactivateGuest", ctx, userID).Return(nil)

		require.NoError(t, svc.ReactivateGuestForRefresh(ctx, userID))
		userRepo.AssertExpectations(t)
	})

	t.Run("inactive registered account remains locked", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		userRepo.On("GetByID", ctx, userID).Return(&models.User{ID: userID, IsActive: false}, nil)

		err := svc.ReactivateGuestForRefresh(ctx, userID)
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
		userRepo.AssertNotCalled(t, "ReactivateGuest", mock.Anything, mock.Anything)
	})
}

func TestUserService_VerifyEmail(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	authRepo := new(mocks.MockAuthRepo)
	userRepo := new(mocks.MockUserRepo)
	svc := NewUserService(userRepo, authRepo, nil, nil, nil)

	authRepo.On("ConsumeEmailVerification", ctx, resetTokenHash("verification-code"), uuid.Nil).Return(userID, nil)
	userRepo.On("GetByID", ctx, userID).Return(&models.User{ID: userID, Email: "verified@example.com", IsVerified: true}, nil)

	user, err := svc.VerifyEmail(ctx, "verification-code", "")
	require.NoError(t, err)
	assert.True(t, user.IsVerified)
}

func TestUserService_GetMe(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)

		u, err := svc.GetMe(ctx, userID)
		require.NoError(t, err)
		assert.Equal(t, userID, u.ID)
	})

	t.Run("not found", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		userRepo.On("GetByID", ctx, userID).Return(nil, errors.New("user not found"))

		_, err := svc.GetMe(ctx, userID)
		require.Error(t, err)
		assert.IsType(t, &api.NotFoundError{}, err)
	})

	t.Run("inactive user", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: false, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)

		_, err := svc.GetMe(ctx, userID)
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
		assert.Equal(t, "account is inactive", err.Error())
	})

	t.Run("unverified user", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: false}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)

		_, err := svc.GetMe(ctx, userID)
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
		assert.Equal(t, "account is not verified", err.Error())
	})

	t.Run("active guest refreshes last-seen activity", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: true, IsGuest: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		userRepo.On("TouchGuestActivity", ctx, userID).Return(nil)

		u, err := svc.GetMe(ctx, userID)
		require.NoError(t, err)
		assert.Equal(t, userID, u.ID)
		userRepo.AssertExpectations(t)
	})
}

func TestUserService_GetMeForAccessToken(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	issuedAt := time.Now().UTC()

	t.Run("active access returns user", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		userRepo.On("GetByAccessToken", ctx, userID, "access-jti", issuedAt).
			Return(user, true, nil)
		userRepo.On("TouchActivity", ctx, userID).Return(nil)

		got, err := svc.GetMeForAccessToken(ctx, userID, "access-jti", issuedAt)
		require.NoError(t, err)
		assert.Same(t, user, got)
		userRepo.AssertExpectations(t)
	})

	t.Run("recent activity skips the write", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		recent := time.Now().Add(-10 * time.Minute)
		user := &models.User{ID: userID, IsActive: true, IsVerified: true, LastActiveAt: &recent}
		userRepo.On("GetByAccessToken", ctx, userID, "access-jti", issuedAt).
			Return(user, true, nil)

		_, err := svc.GetMeForAccessToken(ctx, userID, "access-jti", issuedAt)
		require.NoError(t, err)
		userRepo.AssertNotCalled(t, "TouchActivity", ctx, userID)
	})

	t.Run("failed activity touch does not fail the request", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		userRepo.On("GetByAccessToken", ctx, userID, "access-jti", issuedAt).
			Return(user, true, nil)
		userRepo.On("TouchActivity", ctx, userID).Return(errors.New("write failed"))

		got, err := svc.GetMeForAccessToken(ctx, userID, "access-jti", issuedAt)
		require.NoError(t, err)
		assert.Same(t, user, got)
	})

	t.Run("revoked access is rejected", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		userRepo.On("GetByAccessToken", ctx, userID, "access-jti", issuedAt).
			Return(&models.User{ID: userID}, false, nil)

		_, err := svc.GetMeForAccessToken(ctx, userID, "access-jti", issuedAt)
		require.ErrorIs(t, err, ErrAccessRevoked)
	})

	t.Run("database errors remain visible", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		dbErr := errors.New("database unavailable")
		userRepo.On("GetByAccessToken", ctx, userID, "access-jti", issuedAt).
			Return(nil, false, dbErr)

		_, err := svc.GetMeForAccessToken(ctx, userID, "access-jti", issuedAt)
		require.ErrorIs(t, err, dbErr)
	})
}

func TestUserService_UpdateMe(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		userRepo.On("Update", ctx, user).Return(nil)

		name := "Updated"
		u, err := svc.UpdateMe(ctx, userID, UpdateMeInput{FirstName: &name})
		require.NoError(t, err)
		assert.Equal(t, "Updated", u.FirstName)
		userRepo.AssertNotCalled(t, "SetLanguage", mock.Anything, mock.Anything, mock.Anything)
	})

	t.Run("stores a supported language", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		lang := "nl"
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		userRepo.On("Update", ctx, user).Return(nil)
		userRepo.On("SetLanguage", ctx, userID, &lang).Return(nil)

		u, err := svc.UpdateMe(ctx, userID, UpdateMeInput{Language: &lang})
		require.NoError(t, err)
		require.NotNil(t, u.Language)
		assert.Equal(t, "nl", *u.Language)
		userRepo.AssertExpectations(t)
	})

	t.Run("an empty language clears it", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		old := "de"
		user := &models.User{ID: userID, IsActive: true, IsVerified: true, Language: &old}
		empty := ""
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		userRepo.On("Update", ctx, user).Return(nil)
		userRepo.On("SetLanguage", ctx, userID, (*string)(nil)).Return(nil)

		u, err := svc.UpdateMe(ctx, userID, UpdateMeInput{Language: &empty})
		require.NoError(t, err)
		assert.Nil(t, u.Language)
		userRepo.AssertExpectations(t)
	})

	t.Run("rejects an unsupported language before writing", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)
		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		lang := "it"
		userRepo.On("GetByID", ctx, userID).Return(user, nil)

		_, err := svc.UpdateMe(ctx, userID, UpdateMeInput{Language: &lang})
		var verr *api.ValidationError
		require.ErrorAs(t, err, &verr)
		assert.Equal(t, "language", verr.Field)
		userRepo.AssertNotCalled(t, "Update", mock.Anything, mock.Anything)
		userRepo.AssertNotCalled(t, "SetLanguage", mock.Anything, mock.Anything, mock.Anything)
	})
}

func TestUserService_DeleteMe(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		userRepo.On("SoftDelete", ctx, userID).Return(nil, nil)

		err := svc.DeleteMe(ctx, userID)
		require.NoError(t, err)
	})

	t.Run("one the database could not do leaves them signed in", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		jwtSvc := new(mocks.MockJWTService)
		jwtSvc.On("RevokeUserSessions", userID).Return(nil)
		svc := NewUserService(userRepo, nil, jwtSvc, nil, nil)
		userRepo.On("GetByID", ctx, userID).Return(&models.User{ID: userID, IsActive: true, IsVerified: true, IsGuest: true}, nil)
		userRepo.On("SoftDelete", ctx, userID).Return(nil, errors.New("too busy"))

		require.Error(t, svc.DeleteMe(ctx, userID))
		jwtSvc.AssertNotCalled(t, "RevokeUserSessions", userID)
	})
}

func TestUserService_ChangePassword(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, authRepo, nil, passSvc, nil)

		user := &models.User{ID: userID, PasswordHash: "oldhash", IsActive: true, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		passSvc.On("Compare", "oldhash", "Oldpassword12!").Return(true)
		passSvc.On("Hash", "Newpassword12!").Return("newhash", nil)
		authRepo.On("UpdatePasswordAndRevokeSessions", ctx, userID, "newhash").Return(nil)

		err := svc.ChangePassword(ctx, userID, "Oldpassword12!", "Newpassword12!")
		require.NoError(t, err)
	})

	t.Run("incorrect current password", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, nil, nil, passSvc, nil)

		user := &models.User{ID: userID, PasswordHash: "oldhash", IsActive: true, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		passSvc.On("Compare", "oldhash", "wrong").Return(false)

		err := svc.ChangePassword(ctx, userID, "wrong", "Newpassword12!")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestUserService_RequestPasswordReset(t *testing.T) {
	ctx := context.Background()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, nil, nil, mailSvc)

		user := &models.User{ID: uuid.New(), Email: "test@example.com", IsActive: true, IsVerified: true}
		userRepo.On("GetByEmail", ctx, "test@example.com").Return(user, nil)
		authRepo.On("ReserveLoginAttempt", ctx, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
		authRepo.On("CreatePasswordResetToken", mock.Anything, mock.AnythingOfType("*models.PasswordResetToken")).Return(nil)
		mailSvc.On("SendHTML", user.Email, "Reset your mitlist password", mock.AnythingOfType("string"), mock.AnythingOfType("string")).Return(nil)

		err := svc.RequestPasswordReset(ctx, "test@example.com", "198.51.100.7", "")
		require.NoError(t, err)
		svc.Drain()
		authRepo.AssertExpectations(t)
		mailSvc.AssertExpectations(t)
	})

	t.Run("email not found returns nil", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		userRepo.On("GetByEmail", ctx, "missing@example.com").Return(nil, errors.New("user not found"))

		err := svc.RequestPasswordReset(ctx, "missing@example.com", "198.51.100.7", "")
		require.NoError(t, err)
	})

	t.Run("throttled request sends nothing and says nothing", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, nil, nil, mailSvc)

		authRepo.On("ReserveLoginAttempt", ctx, mock.Anything, mock.Anything, emailCodeSendWindow).Return(false, nil)

		err := svc.RequestPasswordReset(ctx, "test@example.com", "198.51.100.7", "")
		require.NoError(t, err)
		userRepo.AssertNotCalled(t, "GetByEmail", mock.Anything, mock.Anything)
		mailSvc.AssertNotCalled(t, "SendHTML", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
	})
}

func TestUserService_ConfirmPasswordReset(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, authRepo, nil, passSvc, nil)

		passSvc.On("Hash", "Newpassword12!").Return("newhash", nil)
		authRepo.On("ConsumePasswordReset", ctx, resetTokenHash("abc"), "newhash").Return(userID, nil)
		userRepo.On("GetByID", ctx, userID).Return(&models.User{ID: userID, Email: "test@example.com", IsVerified: true}, nil)

		// The account comes back so the handler can sign the person in.
		user, err := svc.ConfirmPasswordReset(ctx, "abc", "Newpassword12!")
		require.NoError(t, err)
		require.NotNil(t, user)
		assert.Equal(t, userID, user.ID)
	})

	t.Run("token already used", func(t *testing.T) {
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(nil, authRepo, nil, passSvc, nil)

		passSvc.On("Hash", "Newpassword12!").Return("newhash", nil)
		authRepo.On("ConsumePasswordReset", ctx, resetTokenHash("used"), "newhash").Return(uuid.Nil, pgx.ErrNoRows)

		_, err := svc.ConfirmPasswordReset(ctx, "used", "Newpassword12!")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})

	t.Run("token expired", func(t *testing.T) {
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(nil, authRepo, nil, passSvc, nil)

		passSvc.On("Hash", "Newpassword12!").Return("newhash", nil)
		authRepo.On("ConsumePasswordReset", ctx, resetTokenHash("expired"), "newhash").Return(uuid.Nil, pgx.ErrNoRows)

		_, err := svc.ConfirmPasswordReset(ctx, "expired", "Newpassword12!")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

// A new name reaches the open apps of the people who see it; what only the
// person sees does not disturb them.
func TestUserService_UpdateMeTellsTheHouseholds(t *testing.T) {
	ctx := context.Background()
	userID, home := uuid.New(), uuid.New()
	hub, events := recordEvents(t)
	userRepo := new(mocks.MockUserRepo)
	svc := NewUserService(userRepo, nil, nil, nil, nil)
	svc.SetHub(hub)
	userRepo.On("GetByID", ctx, userID).Return(&models.User{
		ID: userID, FirstName: "Happy", LastName: "Otter", IsActive: true, IsVerified: true,
	}, nil)
	userRepo.On("Update", ctx, mock.Anything).Return(nil)
	userRepo.On("HouseholdIDs", ctx, userID).Return([]uuid.UUID{home}, nil)

	tips := true
	_, err := svc.UpdateMe(ctx, userID, UpdateMeInput{TipsEmailsEnabled: &tips})
	require.NoError(t, err)
	assert.Empty(t, events())

	name, last := "Aylin", ""
	_, err = svc.UpdateMe(ctx, userID, UpdateMeInput{FirstName: &name, LastName: &last})
	require.NoError(t, err)
	assert.Equal(t, []recordedEvent{{
		Type: "member:updated", GroupID: home.String(),
		Payload: map[string]string{"user_id": userID.String()},
	}}, events())
}

func TestUserService_ClaimAccount(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("guest must use verified conversion", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsGuest: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)

		_, err := svc.ClaimAccount(ctx, userID, ClaimAccountInput{Password: "Password123!", FirstName: "Test", LastName: "User"})
		require.Error(t, err)
		assert.Contains(t, err.Error(), "converted")
	})

	t.Run("verified precreated account can be claimed", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		jwtSvc := new(mocks.MockJWTService)
		passSvc := new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, nil, jwtSvc, passSvc, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: true}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)
		passSvc.On("Hash", "Password123!").Return("hash", nil)
		userRepo.On("Update", ctx, user).Return(nil)
		jwtSvc.On("RevokeUserSessions", userID).Return(nil)

		u, err := svc.ClaimAccount(ctx, userID, ClaimAccountInput{Password: "Password123!", FirstName: "Test", LastName: "User"})
		require.NoError(t, err)
		assert.False(t, u.IsGuest)
		assert.True(t, u.IsActive)
		assert.True(t, u.IsVerified)
	})

	t.Run("already claimed", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		svc := NewUserService(userRepo, nil, nil, nil, nil)

		user := &models.User{ID: userID, IsActive: true, IsVerified: true, PasswordHash: "hash", IsGuest: false}
		userRepo.On("GetByID", ctx, userID).Return(user, nil)

		_, err := svc.ClaimAccount(ctx, userID, ClaimAccountInput{Password: "Password123!"})
		require.Error(t, err)
		assert.IsType(t, &api.ConflictError{}, err)
	})
}

func TestIsNotFound(t *testing.T) {
	assert.True(t, isNotFound(pgx.ErrNoRows))
	assert.True(t, isNotFound(errors.New("user not found")))
	assert.True(t, isNotFound(errors.New("oauth account not found")))
	assert.False(t, isNotFound(nil))
	assert.False(t, isNotFound(errors.New("some other error")))
}

func TestUserServicePushRegistrationInputCaps(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	authRepo := new(mocks.MockAuthRepo)
	svc := NewUserService(nil, authRepo, nil, nil, nil)

	tooLongKey := strings.Repeat("k", 513)
	err := svc.CreatePushSubscription(ctx, &models.PushSubscription{
		UserID: userID, Endpoint: "https://push.example.com/endpoint",
		P256dh: tooLongKey, Auth: "auth",
	})
	var validationErr *api.ValidationError
	require.ErrorAs(t, err, &validationErr)
	assert.Equal(t, "p256dh", validationErr.Field)
	authRepo.AssertNotCalled(t, "CreatePushSubscription", mock.Anything, mock.Anything)

	tooLongToken := strings.Repeat("t", 4097)
	_, err = svc.SaveDeviceToken(ctx, userID, "android", tooLongToken, nil)
	require.ErrorAs(t, err, &validationErr)
	assert.Equal(t, "token", validationErr.Field)
	authRepo.AssertNotCalled(t, "SaveDeviceToken", mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything)
}

func TestUserService_NoEmailProvider(t *testing.T) {
	ctx := context.Background()

	t.Run("password reset is refused, not faked", func(t *testing.T) {
		authRepo := new(mocks.MockAuthRepo)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(new(mocks.MockUserRepo), authRepo, nil, nil, mailSvc)
		svc.SetEmailConfigured(false)

		err := svc.RequestPasswordReset(ctx, "someone@example.com", "198.51.100.7", "")
		require.Error(t, err)
		assert.ErrorIs(t, err, api.ErrEmailUnavailable)
		authRepo.AssertNotCalled(t, "CreatePasswordResetToken", mock.Anything, mock.Anything)
	})

	t.Run("verification resend is a quiet no-op", func(t *testing.T) {
		svc := NewUserService(new(mocks.MockUserRepo), new(mocks.MockAuthRepo), nil, nil, new(mocks.MockMailService))
		svc.SetEmailConfigured(false)
		require.NoError(t, svc.ResendEmailVerification(ctx, "someone@example.com", "", "198.51.100.7", ""))
	})

	t.Run("email is assumed configured unless told otherwise", func(t *testing.T) {
		assert.True(t, NewUserService(nil, nil, nil, nil, nil).EmailConfigured())
	})
}

// Drain bounded by a deadline reports whether the mail work finished.
func TestUserService_DrainContextWaitsForMailWork(t *testing.T) {
	svc := &UserService{}
	release := make(chan struct{})
	svc.afterResponse(context.Background(), "test", func(context.Context) error {
		<-release
		return nil
	})
	short, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	require.False(t, svc.DrainContext(short), "work still running past the deadline")
	close(release)
	require.True(t, svc.DrainContext(context.Background()))
}
