package handlers

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// Polar webhooks against the real billing tables: what a delivery leaves
// behind is decided by SQL (the stale-delivery guard, the household foreign
// key), so these run on Postgres rather than a fake repository.

func newTestBillingService() *services.BillingService {
	return services.NewBillingService(
		repositories.NewBillingRepository(testDB), newTestGroupRepo(), newTestUserRepo(),
		nil, nil, nil, services.BillingConfig{ProductIDSupporter: "prod_supporter"},
	)
}

type polarSubscriptionDelivery struct {
	eventType string
	status    string
	periodEnd time.Time
	// modifiedAt is nil for a subscription Polar has not modified since it
	// was created, which is how subscription.created arrives.
	modifiedAt *time.Time
	groupID    *uuid.UUID
}

func polarSubscriptionPayload(t *testing.T, subID string, userID uuid.UUID, createdAt time.Time, d polarSubscriptionDelivery) []byte {
	t.Helper()
	metadata := map[string]any{"app": "mitlist", "user_id": userID.String()}
	if d.groupID != nil {
		metadata["group_id"] = d.groupID.String()
	}
	data := map[string]any{
		"id":                   subID,
		"status":               d.status,
		"amount":               2000,
		"currency":             "eur",
		"recurring_interval":   "year",
		"current_period_end":   d.periodEnd.UTC().Format(time.RFC3339Nano),
		"cancel_at_period_end": false,
		"created_at":           createdAt.UTC().Format(time.RFC3339Nano),
		"modified_at":          nil,
		"customer_id":          "cust_" + subID,
		"product_id":           "prod_yearly",
		"metadata":             metadata,
		"customer":             map[string]any{"external_id": userID.String()},
		"product":              map[string]any{"metadata": map[string]any{"app": "mitlist"}},
	}
	if d.modifiedAt != nil {
		data["modified_at"] = d.modifiedAt.UTC().Format(time.RFC3339Nano)
	}
	payload, err := json.Marshal(map[string]any{"type": d.eventType, "data": data})
	require.NoError(t, err)
	return payload
}

func TestPolarRenewalStillAppliesAfterTheCoveredHouseholdIsDeleted(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	svc := newTestBillingService()
	owner := createTestUser(t, "billing-deleted-house@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Covered house")
	created := time.Now().Add(-48 * time.Hour)
	firstPeriodEnd := time.Now().Add(24 * time.Hour)

	require.NoError(t, svc.ApplyWebhookEvent(ctx, uuid.NewString(), polarSubscriptionPayload(t, "sub_deleted_house", owner.ID, created,
		polarSubscriptionDelivery{eventType: "subscription.active", status: "active", periodEnd: firstPeriodEnd, modifiedAt: &created, groupID: &house.ID})))

	// The household the checkout named is deleted. Every later delivery for
	// the subscription still carries that household in its checkout metadata.
	_, err := newTestGroupRepo().DeleteGroup(ctx, house.ID, owner.ID)
	require.NoError(t, err)

	renewed := time.Now()
	nextPeriodEnd := time.Now().Add(365 * 24 * time.Hour)
	err = svc.ApplyWebhookEvent(ctx, uuid.NewString(), polarSubscriptionPayload(t, "sub_deleted_house", owner.ID, created,
		polarSubscriptionDelivery{eventType: "subscription.updated", status: "active", periodEnd: nextPeriodEnd, modifiedAt: &renewed, groupID: &house.ID}))
	require.NoError(t, err, "a renewal must be recorded even though the household it was bought for is gone")

	live, err := svc.GetUserSubscription(ctx, owner.ID)
	require.NoError(t, err)
	require.NotNil(t, live, "the renewed subscription is live")
	require.WithinDuration(t, nextPeriodEnd, *live.CurrentPeriodEnd, time.Second, "the renewal's period end is stored")
	require.Nil(t, live.PrimaryGroupID, "a deleted household is not pinned back")

	// A checkout whose household was deleted before the first delivery landed.
	gone := uuid.New()
	err = svc.ApplyWebhookEvent(ctx, uuid.NewString(), polarSubscriptionPayload(t, "sub_gone_house", owner.ID, renewed,
		polarSubscriptionDelivery{eventType: "subscription.active", status: "active", periodEnd: nextPeriodEnd, modifiedAt: &renewed, groupID: &gone}))
	require.NoError(t, err, "a paid subscription is recorded even when its household no longer exists")
}

func TestPolarUndatedRedeliveryDoesNotRollBackNewerState(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	svc := newTestBillingService()
	owner := createTestUser(t, "billing-undated@example.com", "Password123!")
	created := time.Now().Add(-2 * time.Hour)
	periodEnd := time.Now().Add(30 * 24 * time.Hour)
	revoked := time.Now().Add(-time.Hour)

	require.NoError(t, svc.ApplyWebhookEvent(ctx, uuid.NewString(), polarSubscriptionPayload(t, "sub_undated", owner.ID, created,
		polarSubscriptionDelivery{eventType: "subscription.revoked", status: "canceled", periodEnd: periodEnd, modifiedAt: &revoked})))

	// Polar retries the subscription.created delivery that failed earlier. A
	// subscription that was never modified carries no modified_at.
	require.NoError(t, svc.ApplyWebhookEvent(ctx, uuid.NewString(), polarSubscriptionPayload(t, "sub_undated", owner.ID, created,
		polarSubscriptionDelivery{eventType: "subscription.created", status: "active", periodEnd: periodEnd})))

	live, err := svc.GetUserSubscription(ctx, owner.ID)
	require.NoError(t, err)
	require.Nil(t, live, "a late subscription.created must not bring a revoked subscription back")

	// The same for the supporter pack: a late order.created (pending, never
	// modified) after order.paid.
	paidAt := time.Now().Add(-time.Minute)
	order := func(eventType, status string, modified *time.Time) []byte {
		data := map[string]any{
			"id": "order_undated", "status": status, "paid": status == "paid", "total_amount": 499,
			"currency": "eur", "product_id": "prod_supporter", "customer_id": "cust_1",
			"created_at":  created.UTC().Format(time.RFC3339Nano),
			"modified_at": nil,
			"metadata":    map[string]any{"app": "mitlist", "user_id": owner.ID.String(), "kind": "supporter"},
			"customer":    map[string]any{"external_id": owner.ID.String()},
			"product":     map[string]any{"metadata": map[string]any{"app": "mitlist"}},
		}
		if modified != nil {
			data["modified_at"] = modified.UTC().Format(time.RFC3339Nano)
		}
		payload, err := json.Marshal(map[string]any{"type": eventType, "data": data})
		require.NoError(t, err)
		return payload
	}
	require.NoError(t, svc.ApplyWebhookEvent(ctx, uuid.NewString(), order("order.paid", "paid", &paidAt)))
	require.NoError(t, svc.ApplyWebhookEvent(ctx, uuid.NewString(), order("order.created", "pending", nil)))

	supporter, err := svc.IsSupporter(ctx, owner.ID)
	require.NoError(t, err)
	require.True(t, supporter, "a late order.created must not undo a paid supporter order")
}
