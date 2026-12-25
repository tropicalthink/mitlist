package handlers

import (
	"context"
	"sync/atomic"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// A guest who saves their account gives a name with it. Housemates' open apps
// kept saying "Happy Otter" until something else made them read the household.
func TestGuest_SavingTheAccountTellsHousematesTheNewName(t *testing.T) {
	w := newClaimWorld(t)
	execSQL(t, "UPDATE users SET is_guest = TRUE WHERE id = ANY($1)", []any{w.alice.ID, w.bob.ID})
	hub := sse.New()
	var told atomic.Int32
	hub.OnPublish(func(e sse.Event) {
		if e.Type == "member:updated" {
			told.Add(1)
		}
	})
	mail := &captureMailService{}
	guests := services.NewGuestServiceWithAuth(newTestUserRepo(), testJWT, newTestPasswordService(), newTestAuthRepo())
	guests.SetHub(hub)
	letters := services.NewLetters(repositories.NewLetterRepository(testDB), newTestUserRepo(), mail, "test secret", "")
	guests.SetLetters(letters)
	users := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService())
	users.SetHub(hub)
	users.SetLetters(letters)
	ctx := context.Background()

	// Without an email provider the account is saved at once.
	guests.SetEmailConfigured(false)
	_, err := guests.ConvertGuest(ctx, w.alice.ID, "sam-name@example.com", "correct-Horse-7", "Sam", "", "en")
	require.NoError(t, err)
	assert.EqualValues(t, 1, told.Load())

	// With one, once the emailed code is proven.
	guests.SetEmailConfigured(true)
	made, err := guests.ConvertGuest(ctx, w.bob.ID, "alex-name@example.com", "correct-Horse-7", "Alex", "", "en")
	require.NoError(t, err)
	assert.EqualValues(t, 1, told.Load(), "nothing is saved yet")
	letters.Deliver(ctx)
	_, err = users.VerifyEmail(ctx, mail.verificationCodeFor(t, "alex-name@example.com"), made.Claim.String())
	require.NoError(t, err)
	assert.EqualValues(t, 2, told.Load())
}
