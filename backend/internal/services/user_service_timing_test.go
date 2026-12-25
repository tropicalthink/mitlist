package services

import (
	"context"
	"errors"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

// fakeLetters records what is asked of Letters.
type fakeLetters struct {
	down    bool
	signUps []fakeSignUp
	resends []uuid.UUID
	resets  []string
	claims  []models.EmailClaim
}

type fakeSignUp struct {
	claim  models.EmailClaim
	wanted bool
}

func (f *fakeLetters) Ready() error {
	if f.down {
		return &api.EmailDownError{}
	}
	return nil
}

func (f *fakeLetters) SignUp(_ context.Context, claim *models.EmailClaim, wanted bool, _ string) error {
	f.signUps = append(f.signUps, fakeSignUp{*claim, wanted})
	return nil
}

func (f *fakeLetters) Resend(_ context.Context, claimID uuid.UUID, _, _ string) error {
	f.resends = append(f.resends, claimID)
	return nil
}

func (f *fakeLetters) Reset(_ context.Context, email, _ string) error {
	f.resets = append(f.resets, email)
	return nil
}

func (f *fakeLetters) Upgrade(_ context.Context, claim *models.EmailClaim, _ string) error {
	f.claims = append(f.claims, *claim)
	return nil
}

// Sign-up, resend and password reset must not say by their timing whether an
// address has an account or a pending sign-up. Up to the answer, both kinds
// of address ask exactly the same of the database and the password hash; the
// rest is the letters' work, after it.
func TestUserService_SignUpTimingSaysNothingAboutTheAddress(t *testing.T) {
	calls := func(email string, owner *models.User, lookup error) (made []string) {
		userRepo, authRepo, passSvc := new(mocks.MockUserRepo), new(mocks.MockAuthRepo), new(mocks.MockPasswordService)
		svc := NewUserService(userRepo, authRepo, new(mocks.MockJWTService), passSvc)
		letters := &fakeLetters{}
		svc.SetLetters(letters)
		userRepo.On("GetByEmail", mock.Anything, email).Return(owner, lookup)
		authRepo.On("ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)
		passSvc.On("Hash", "Password123!").Return("hashed", nil)
		_, claim, err := svc.Register(context.Background(), RegisterInput{Email: email, Password: "Password123!"})
		require.NoError(t, err)
		assert.NotEqual(t, uuid.Nil, claim)
		for _, m := range [][]mock.Call{userRepo.Calls, authRepo.Calls, passSvc.Calls} {
			for _, c := range m {
				made = append(made, c.Method)
			}
		}
		require.Len(t, letters.signUps, 1)
		assert.Equal(t, owner == nil, letters.signUps[0].wanted)
		return append(made, "letter")
	}
	assert.Equal(t,
		calls("new@example.com", nil, errors.New("user not found")),
		calls("owned@example.com", &models.User{ID: uuid.New(), IsVerified: true}, nil))
}

func TestUserService_ResendTimingSaysNothingAboutAPendingSignUp(t *testing.T) {
	authRepo := new(mocks.MockAuthRepo)
	svc := NewUserService(new(mocks.MockUserRepo), authRepo, nil, nil)
	letters := &fakeLetters{}
	svc.SetLetters(letters)
	claim := uuid.New()
	authRepo.On("ReserveLoginAttempt", mock.Anything, mock.Anything, mock.Anything, emailCodeSendWindow).Return(true, nil)

	require.NoError(t, svc.ResendEmailVerification(context.Background(), "pending@example.com", claim.String(), "198.51.100.7", ""))
	assert.Equal(t, []uuid.UUID{claim}, letters.resends)
	for _, c := range authRepo.Calls {
		assert.Equal(t, "ReserveLoginAttempt", c.Method, "nothing about the address is asked before the answer")
	}
}
