package services

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/mock"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

// Sign-up and password reset must not say by their timing whether an address
// has an account. The tests block the work only one kind of address needs
// (storing a claim or reset token, mailing a code) and require the answer
// anyway, so they hold without measuring a clock. The generous wait only
// bounds how long a regression takes to fail.
const answerBound = 10 * time.Second

func answersWithin(t *testing.T, what string, call func()) {
	t.Helper()
	answered := make(chan struct{})
	go func() {
		call()
		close(answered)
	}()
	select {
	case <-answered:
	case <-time.After(answerBound):
		t.Fatalf("%s waited on work only some addresses need, so its timing tells them apart", what)
	}
}

func waitFor(t *testing.T, done <-chan struct{}, what string) {
	t.Helper()
	select {
	case <-done:
	case <-time.After(answerBound):
		t.Fatalf("%s never happened", what)
	}
}

func TestUserService_SignUpTimingSaysNothingAboutTheAddress(t *testing.T) {
	ctx := context.Background()

	t.Run("a new address answers before its claim is stored or its code mailed", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, new(mocks.MockJWTService), passSvc, mailSvc)

		release, mailed := make(chan struct{}), make(chan struct{})
		userRepo.On("GetByEmail", mock.Anything, "new@example.com").Return(nil, errors.New("user not found"))
		authRepo.On("ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
		passSvc.On("Hash", "Password123!").Return("hashed", nil)
		authRepo.On("CreateEmailClaim", mock.Anything, mock.Anything, mock.Anything, mock.Anything).
			Run(func(mock.Arguments) { <-release }).Return(nil)
		mailSvc.On("SendHTML", "new@example.com", mock.Anything, mock.Anything, mock.Anything).
			Run(func(mock.Arguments) { close(mailed) }).Return(nil)

		answersWithin(t, "sign-up", func() {
			_, _, _ = svc.Register(ctx, RegisterInput{Email: "new@example.com", Password: "Password123!"})
		})
		close(release)
		waitFor(t, mailed, "mailing the sign-up code")
	})

	t.Run("an address an account owns pays for the same password hash", func(t *testing.T) {
		userRepo := new(mocks.MockUserRepo)
		authRepo := new(mocks.MockAuthRepo)
		passSvc := new(mocks.MockPasswordService)
		mailSvc := new(mocks.MockMailService)
		svc := NewUserService(userRepo, authRepo, new(mocks.MockJWTService), passSvc, mailSvc)

		userRepo.On("GetByEmail", mock.Anything, "owned@example.com").Return(&models.User{ID: uuid.New(), Email: "owned@example.com", IsVerified: true}, nil)
		authRepo.On("ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
		passSvc.On("Hash", "Password123!").Return("hashed", nil)

		_, _, _ = svc.Register(ctx, RegisterInput{Email: "owned@example.com", Password: "Password123!"})
		passSvc.AssertCalled(t, "Hash", "Password123!")
		authRepo.AssertCalled(t, "ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow)
		authRepo.AssertNotCalled(t, "CreateEmailClaim", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
		mailSvc.AssertNotCalled(t, "SendHTML", mock.Anything, mock.Anything, mock.Anything, mock.Anything)
	})
}

func TestUserService_PasswordResetTimingSaysNothingAboutTheAddress(t *testing.T) {
	ctx := context.Background()
	userRepo := new(mocks.MockUserRepo)
	authRepo := new(mocks.MockAuthRepo)
	mailSvc := new(mocks.MockMailService)
	svc := NewUserService(userRepo, authRepo, nil, nil, mailSvc)

	release, mailed := make(chan struct{}), make(chan struct{})
	user := &models.User{ID: uuid.New(), Email: "owner@example.com", IsActive: true, IsVerified: true}
	userRepo.On("GetByEmail", mock.Anything, "owner@example.com").Return(user, nil)
	authRepo.On("ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
	authRepo.On("CreatePasswordResetToken", mock.Anything, mock.Anything).
		Run(func(mock.Arguments) { <-release }).Return(nil)
	mailSvc.On("SendHTML", "owner@example.com", mock.Anything, mock.Anything, mock.Anything).
		Run(func(mock.Arguments) { close(mailed) }).Return(nil)

	answersWithin(t, "password reset", func() {
		_ = svc.RequestPasswordReset(ctx, "owner@example.com", "198.51.100.7", "")
	})
	close(release)
	waitFor(t, mailed, "mailing the reset code")
}

// A resend renews a code only for an address with a pending sign-up. Its
// answer must not wait on that renewal or the mail, or its timing would say
// which addresses have one.
func TestUserService_ResendTimingSaysNothingAboutAPendingSignUp(t *testing.T) {
	ctx := context.Background()
	authRepo := new(mocks.MockAuthRepo)
	mailSvc := new(mocks.MockMailService)
	svc := NewUserService(new(mocks.MockUserRepo), authRepo, nil, nil, mailSvc)

	claim := uuid.New()
	release, mailed := make(chan struct{}), make(chan struct{})
	authRepo.On("ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
	authRepo.On("RenewEmailClaim", mock.Anything, claim, "pending@example.com", mock.Anything, mock.Anything).
		Run(func(mock.Arguments) { <-release }).Return(true, nil)
	mailSvc.On("SendHTML", "pending@example.com", mock.Anything, mock.Anything, mock.Anything).
		Run(func(mock.Arguments) { close(mailed) }).Return(nil)

	answersWithin(t, "resend", func() {
		_ = svc.ResendEmailVerification(ctx, "pending@example.com", claim.String(), "198.51.100.7", "")
	})
	close(release)
	waitFor(t, mailed, "mailing the renewed code")
}
