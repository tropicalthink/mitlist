package handlers

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/services/playstore"
)

// Google refunds a purchase nobody acknowledges within three days. The app
// acknowledges only if it lives to see the verified result; the server, which
// verified it, acknowledges it too.
func TestGooglePurchaseIsAcknowledgedByTheServer(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	svc, playAPI := newGoogleBillingService(t)
	owner := createTestUser(t, "billing-google-ack@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Ack house")

	pending := playSubscription(owner.ID, time.Now().Add(30*24*time.Hour), "")
	pending["acknowledgementState"] = "ACKNOWLEDGEMENT_STATE_PENDING"
	playAPI.set("token-unacked", pending)
	_, err := svc.VerifyGooglePurchase(ctx, owner.ID, house.ID, "token-unacked")
	require.NoError(t, err)
	require.Equal(t, []string{"token-unacked"}, playAPI.acks, "a verified purchase is acknowledged")

	// A purchase the app never verified arrives as a notification only.
	playAPI.set("token-notified", pending)
	require.NoError(t, svc.ApplyGoogleNotification(ctx, playNotification(t, "token-notified", playstore.NotificationPurchased)))
	require.Equal(t, []string{"token-unacked", "token-notified"}, playAPI.acks)

	acked := playSubscription(owner.ID, time.Now().Add(30*24*time.Hour), "")
	acked["acknowledgementState"] = "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED"
	playAPI.set("token-acked", acked)
	_, err = svc.VerifyGooglePurchase(ctx, owner.ID, house.ID, "token-acked")
	require.NoError(t, err)
	require.Len(t, playAPI.acks, 2, "an acknowledged purchase is not acknowledged again")
}

// The state Google returns is the state when it was asked. A fetch that took
// its time must not stamp its (older) answer later than a quicker, newer one.
func TestGoogleStateIsStampedWhenItWasAsked(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	svc, playAPI := newGoogleBillingService(t)
	owner := createTestUser(t, "billing-google-stamp@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Stamp house")

	var asked time.Time
	playAPI.onGet = func() {
		asked = time.Now()
		time.Sleep(200 * time.Millisecond)
	}
	playAPI.set("token-slow", playSubscription(owner.ID, time.Now().Add(30*24*time.Hour), ""))
	_, err := svc.VerifyGooglePurchase(ctx, owner.ID, house.ID, "token-slow")
	require.NoError(t, err)

	var stamped time.Time
	require.NoError(t, testDB.QueryRow(ctx,
		`SELECT provider_modified_at FROM billing_subscriptions WHERE provider = 'google' AND provider_subscription_id = 'token-slow'`).Scan(&stamped))
	require.False(t, stamped.After(asked), "stamped %v, but Google was asked at %v", stamped, asked)
}

// A Pub/Sub topic can carry other apps' events. Refusing them makes Pub/Sub
// redeliver them for a week; they are acknowledged and left alone.
func TestGoogleNotificationForAnotherAppIsAcknowledged(t *testing.T) {
	clearTables(t)
	svc, _ := newGoogleBillingService(t)
	for name, inner := range map[string]map[string]any{
		"another app": {"packageName": "com.example.other", "subscriptionNotification": map[string]any{
			"version": "1.0", "notificationType": 4, "purchaseToken": "t", "subscriptionId": "premium"}},
		"another subscription": {"packageName": "me.mitlist", "subscriptionNotification": map[string]any{
			"version": "1.0", "notificationType": 4, "purchaseToken": "t", "subscriptionId": "something-else"}},
	} {
		raw, err := json.Marshal(inner)
		require.NoError(t, err)
		body, err := json.Marshal(map[string]any{"message": map[string]any{
			"data": base64.StdEncoding.EncodeToString(raw), "messageId": uuid.NewString()}})
		require.NoError(t, err)
		err = svc.ApplyGoogleNotification(context.Background(), body)
		require.ErrorIs(t, err, services.ErrEventIgnored, name)
	}
}

// Two people joining with the same code as the household's last free seat
// opens: one gets in, the other gets the paywall.
func TestSimultaneousJoinsCannotBothTakeTheLastFreeSeat(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	billing := services.NewBillingService(
		repositories.NewBillingRepository(testDB), newTestGroupRepo(), newTestUserRepo(),
		nil, nil, nil, services.BillingConfig{FreeMemberLimit: 2},
	)
	groups := services.NewGroupService(newTestGroupRepo(), newTestUserRepo())
	groups.SetMemberGate(billing)
	owner := createTestUser(t, "join-race-owner@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "One seat left")
	invite, err := groups.InviteMember(ctx, owner.ID, house.ID, "member")
	require.NoError(t, err)

	const joiners = 8
	var wg sync.WaitGroup
	results := make([]error, joiners)
	start := make(chan struct{})
	for i := range joiners {
		user := createTestUser(t, fmt.Sprintf("join-race-%d@example.com", i), "Password123!")
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			_, results[i] = groups.JoinGroup(ctx, user.ID, invite.Code)
		}()
	}
	close(start)
	wg.Wait()

	joined, refused := 0, 0
	for _, err := range results {
		var payment *api.PaymentRequiredError
		switch {
		case err == nil:
			joined++
		case errors.As(err, &payment):
			refused++
		default:
			t.Fatalf("unexpected join error: %v", err)
		}
	}
	require.Equal(t, 1, joined, "exactly one joiner takes the last free seat")
	require.Equal(t, joiners-1, refused)
	count, err := repositories.NewBillingRepository(testDB).CountGroupMembers(ctx, house.ID)
	require.NoError(t, err)
	require.Equal(t, 2, count)
}

// More people join at once than the server has database connections: each held
// one while the first in line needed a second, and nobody got in.
func TestMorePeopleJoinAtOnceThanThereAreConnections(t *testing.T) {
	clearTables(t)
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	cfg := testDB.Config()
	cfg.MaxConns = 4
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	defer pool.Close()
	houses, users := repositories.NewGroupRepository(pool), repositories.NewUserRepository(pool)
	groups := services.NewGroupService(houses, users)
	groups.SetMemberGate(services.NewBillingService(
		repositories.NewBillingRepository(pool), houses, users, nil, nil, nil, services.BillingConfig{FreeMemberLimit: 100},
	))
	owner := createTestUser(t, "dorm-owner@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Dormitory")
	invite, err := groups.InviteMember(ctx, owner.ID, house.ID, "member")
	require.NoError(t, err)

	errs, start := make(chan error, 12), make(chan struct{})
	for i := range cap(errs) {
		user := createTestUser(t, fmt.Sprintf("dorm-%d@example.com", i), "Password123!")
		go func() {
			<-start
			_, err := groups.JoinGroup(ctx, user.ID, invite.Code)
			errs <- err
		}()
	}
	close(start)
	for range cap(errs) {
		assert.NoError(t, <-errs)
	}
}

// A remembered delivery id only serves to spot a redelivery, and no provider
// redelivers after a week. Older ones are forgotten; recent ones still dedupe.
func TestOldWebhookDeliveryIDsArePruned(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	repo := repositories.NewBillingRepository(testDB)
	_, err := testDB.Exec(ctx, `DELETE FROM billing_webhook_events`)
	require.NoError(t, err)

	fresh, err := repo.MarkWebhookEventProcessed(ctx, "polar:old", "polar", "subscription.active")
	require.NoError(t, err)
	require.True(t, fresh)
	_, err = testDB.Exec(ctx, `UPDATE billing_webhook_events SET processed_at = NOW() - INTERVAL '40 days' WHERE id = 'polar:old'`)
	require.NoError(t, err)
	_, err = repo.MarkWebhookEventProcessed(ctx, "polar:recent", "polar", "subscription.active")
	require.NoError(t, err)

	pruned, err := newTestBillingService().PruneWebhookEvents(ctx)
	require.NoError(t, err)
	require.EqualValues(t, 1, pruned)

	fresh, err = repo.MarkWebhookEventProcessed(ctx, "polar:recent", "polar", "subscription.active")
	require.NoError(t, err)
	require.False(t, fresh, "a recent delivery is still recognised as a redelivery")
}
