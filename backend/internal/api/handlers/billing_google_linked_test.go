package handlers

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/services/playstore"
)

// fakePlayAPI answers the Play Developer API calls the billing service makes:
// the service-account token exchange and purchases.subscriptionsv2.get.
type fakePlayAPI struct {
	mu   sync.Mutex
	subs map[string]map[string]any // purchase token -> SubscriptionPurchaseV2
	// acks lists the purchase tokens acknowledged, in order.
	acks []string
	// onGet, when set, runs as each subscription fetch arrives.
	onGet func()
}

func (f *fakePlayAPI) set(token string, sub map[string]any) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.subs[token] = sub
}

func (f *fakePlayAPI) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path == "/token" {
		_ = json.NewEncoder(w).Encode(map[string]any{"access_token": "fake", "token_type": "Bearer", "expires_in": 3600})
		return
	}
	const ackPrefix = "/androidpublisher/v3/applications/me.mitlist/purchases/subscriptions/premium/tokens/"
	if r.Method == http.MethodPost && strings.HasPrefix(r.URL.Path, ackPrefix) && strings.HasSuffix(r.URL.Path, ":acknowledge") {
		f.mu.Lock()
		f.acks = append(f.acks, strings.TrimSuffix(strings.TrimPrefix(r.URL.Path, ackPrefix), ":acknowledge"))
		f.mu.Unlock()
		w.WriteHeader(http.StatusOK)
		return
	}
	const prefix = "/androidpublisher/v3/applications/me.mitlist/purchases/subscriptionsv2/tokens/"
	if !strings.HasPrefix(r.URL.Path, prefix) {
		http.NotFound(w, r)
		return
	}
	if f.onGet != nil {
		f.onGet()
	}
	f.mu.Lock()
	sub, ok := f.subs[strings.TrimPrefix(r.URL.Path, prefix)]
	f.mu.Unlock()
	if !ok {
		http.NotFound(w, r)
		return
	}
	_ = json.NewEncoder(w).Encode(sub)
}

func playSubscription(userID uuid.UUID, expiry time.Time, linkedToken string) map[string]any {
	sub := map[string]any{
		"subscriptionState":          playstore.StateActive,
		"externalAccountIdentifiers": map[string]any{"obfuscatedExternalAccountId": userID.String()},
		"lineItems": []map[string]any{{
			"productId":        "premium",
			"expiryTime":       expiry.UTC().Format(time.RFC3339),
			"offerDetails":     map[string]any{"basePlanId": "premium-yearly"},
			"autoRenewingPlan": map[string]any{"autoRenewEnabled": true},
		}},
	}
	if linkedToken != "" {
		sub["linkedPurchaseToken"] = linkedToken
	}
	return sub
}

func newGoogleBillingService(t *testing.T) (*services.BillingService, *fakePlayAPI) {
	t.Helper()
	api := &fakePlayAPI{subs: map[string]map[string]any{}}
	srv := httptest.NewServer(api)
	t.Cleanup(srv.Close)

	key, err := rsa.GenerateKey(rand.Reader, 2048)
	require.NoError(t, err)
	der, err := x509.MarshalPKCS8PrivateKey(key)
	require.NoError(t, err)
	account, err := json.Marshal(map[string]any{
		"type":           "service_account",
		"client_email":   "billing@mitlist-test.iam.gserviceaccount.com",
		"private_key_id": "test",
		"private_key":    string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})),
		"token_uri":      srv.URL + "/token",
	})
	require.NoError(t, err)

	google := playstore.New(playstore.Config{
		PackageName: "me.mitlist", ServiceAccountJSON: string(account),
		SubscriptionID: "premium", BasePlanMonthly: "premium-monthly", BasePlanYearly: "premium-yearly",
		APIBaseURL: srv.URL,
	})
	require.True(t, google.Enabled())
	svc := services.NewBillingService(
		repositories.NewBillingRepository(testDB), newTestGroupRepo(), newTestUserRepo(),
		nil, nil, google, services.BillingConfig{GoogleProductMonthly: "premium-monthly", GoogleProductYearly: "premium-yearly"},
	)
	return svc, api
}

func playNotification(t *testing.T, token string, notificationType int) []byte {
	t.Helper()
	inner, err := json.Marshal(map[string]any{
		"packageName": "me.mitlist",
		"subscriptionNotification": map[string]any{
			"version": "1.0", "notificationType": notificationType,
			"purchaseToken": token, "subscriptionId": "premium",
		},
	})
	require.NoError(t, err)
	body, err := json.Marshal(map[string]any{
		"message": map[string]any{"data": base64.StdEncoding.EncodeToString(inner), "messageId": uuid.NewString()},
	})
	require.NoError(t, err)
	return body
}

// Re-subscribing in the Play Store before the old period lapses, or changing
// plan there, issues a new purchase token that names the old one. Google then
// reports the new token only, and the old one is superseded.
func TestGoogleReplacementPurchaseKeepsTheHouseholdCovered(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	svc, playAPI := newGoogleBillingService(t)
	owner := createTestUser(t, "billing-google-linked@example.com", "Password123!")
	house := createGroceryTestGroup(t, owner.ID, "Android house")

	playAPI.set("token-old", playSubscription(owner.ID, time.Now().Add(5*24*time.Hour), ""))
	_, err := svc.VerifyGooglePurchase(ctx, owner.ID, house.ID, "token-old")
	require.NoError(t, err)
	ent, err := svc.GetHouseholdEntitlement(ctx, owner.ID, house.ID)
	require.NoError(t, err)
	require.True(t, ent.Premium, "the purchase covers the household it was bought for")

	playAPI.set("token-new", playSubscription(owner.ID, time.Now().Add(365*24*time.Hour), "token-old"))
	require.NoError(t, svc.ApplyGoogleNotification(ctx, playNotification(t, "token-new", playstore.NotificationPurchased)))

	ent, err = svc.GetHouseholdEntitlement(ctx, owner.ID, house.ID)
	require.NoError(t, err)
	require.True(t, ent.Premium, "the replacement purchase keeps covering the same household")
}
