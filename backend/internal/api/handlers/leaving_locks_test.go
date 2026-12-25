package handlers

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// A list is charged as an expense on one connection while another keeps the
// household: an account deletion that takes the person first and the household
// after waited for the one and was waited for by the other, where the database
// cannot see it, and the household stood still for ten seconds.
func TestDeletingAnAccount_WaitsForTheHouseholdBeforeItTakesThePerson(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	charging, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer charging.Rollback(ctx)
	_, err = charging.Exec(ctx, "SELECT 1 FROM groups WHERE id = $1 FOR SHARE", w.group.ID)
	require.NoError(t, err)

	deleted := make(chan error, 1)
	go func() {
		_, err := repositories.NewUserRepository(testDB).SoftDelete(ctx, w.carol.ID)
		deleted <- err
	}()
	time.Sleep(300 * time.Millisecond)
	naming, err := testDB.Begin(ctx)
	require.NoError(t, err)
	_, err = naming.Exec(ctx, "SET LOCAL lock_timeout = '2s'")
	require.NoError(t, err)
	_, err = naming.Exec(ctx, "SELECT 1 FROM users WHERE id = $1 FOR KEY SHARE", w.carol.ID)
	assert.NoError(t, err)
	_ = naming.Rollback(ctx)
	require.NoError(t, charging.Rollback(ctx))
	require.NoError(t, <-deleted)
}

// A calendar shared in the moment its owner is taken out of the household is
// not shared with it afterwards.
func TestSharingACalendar_WhileMovingOut(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	conn, cal := uuid.New(), uuid.New()
	execSQL(t, "INSERT INTO calendar_connections (id, user_id, kind, name, device_id) VALUES ($1, $2, 'device', 'phone', 'carol')", conn, w.carol.ID)
	execSQL(t, "INSERT INTO external_calendars (id, connection_id, user_id, external_id, name) VALUES ($1, $2, $3, 'own', 'own')", cal, conn, w.carol.ID)
	repo := repositories.NewExternalCalendarRepository(testDB)
	share := []models.CalendarShare{{GroupID: w.group.ID, Visibility: models.ShareVisibilityDetails}}
	shares := func() (n int) {
		require.NoError(t, testDB.QueryRow(ctx, "SELECT count(*) FROM external_calendar_shares WHERE calendar_id = $1", cal).Scan(&n))
		return n
	}
	_, err := repo.ReplaceShares(ctx, cal, w.carol.ID, share)
	require.NoError(t, err)
	assert.Equal(t, 1, shares())

	leaving, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer leaving.Rollback(ctx)
	_, err = repositories.EndAccountMemberships(ctx, leaving, []uuid.UUID{w.carol.ID})
	require.NoError(t, err)
	shared := make(chan error, 1)
	go func() {
		_, err := repo.ReplaceShares(ctx, cal, w.carol.ID, share)
		shared <- err
	}()
	time.Sleep(200 * time.Millisecond)
	require.NoError(t, leaving.Commit(ctx))
	require.NoError(t, <-shared)
	assert.Zero(t, shares())
}

// While a list is charged as an expense, a housemate still adds to it at once.
func TestChargingAList_DoesNotHoldUpWhoeverAddsToIt(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	list := uuid.New()
	execSQL(t, "INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')", list, w.group.ID)
	execSQL(t, "INSERT INTO list_items (id, list_id, name, price_cents, added_by) VALUES ($1, $2, 'Milk', 250, $3)", uuid.New(), list, w.carol.ID)
	stop := errors.New("not today")
	err := repositories.NewListRepository(testDB).GenerateExpenseOnce(ctx, list, func(now repositories.ListCharge) (*models.Expense, []models.Split, error) {
		assert.EqualValues(t, 250, now.TotalCents)
		adding, err := testDB.Begin(ctx)
		require.NoError(t, err)
		defer adding.Rollback(ctx)
		_, err = adding.Exec(ctx, "SET LOCAL lock_timeout = '1s'")
		require.NoError(t, err)
		_, err = adding.Exec(ctx, "INSERT INTO list_items (id, list_id, name, added_by) VALUES ($1, $2, 'Bread', $3)", uuid.New(), list, w.carol.ID)
		assert.NoError(t, err)
		return nil, nil, stop
	})
	require.ErrorIs(t, err, stop)
}

// The phone renews its widget's access while its owner deletes the account:
// neither holds what the other still needs.
func TestDeletingAnAccount_WhileTheWidgetRenewsItsAccess(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	repo := repositories.NewIntegrationCredentialRepository(testDB)
	until := time.Now().Add(time.Hour)
	renew := func(hash string) error {
		return repo.ReplaceWidgetCredential(ctx, &models.IntegrationCredential{
			UserID: w.carol.ID, Name: "widget", Kind: repositories.CredentialKindWidget, TokenPrefix: "ml_int_x",
			GroupIDs: []uuid.UUID{w.group.ID}, Scopes: []string{"lists:read"}, DeviceID: "carols-phone", ExpiresAt: &until,
		}, hash)
	}
	require.NoError(t, renew(uuid.NewString()))

	deleting, err := testDB.Begin(ctx)
	require.NoError(t, err)
	defer deleting.Rollback(ctx)
	_, err = deleting.Exec(ctx, "SELECT 1 FROM users WHERE id = $1 FOR UPDATE", w.carol.ID)
	require.NoError(t, err)
	renewed := make(chan error, 1)
	go func() { renewed <- renew(uuid.NewString()) }()
	time.Sleep(300 * time.Millisecond)
	_, err = deleting.Exec(ctx, "SET LOCAL lock_timeout = '500ms'")
	require.NoError(t, err)
	_, err = deleting.Exec(ctx, "UPDATE integration_credentials SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL", w.carol.ID)
	assert.NoError(t, err)
	_ = deleting.Rollback(ctx)
	require.NoError(t, <-renewed)
}
