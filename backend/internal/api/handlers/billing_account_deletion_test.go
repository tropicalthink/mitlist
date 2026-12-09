package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/services/polar"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// fakePolarAPI answers Polar's "update subscription" call, the one that
// cancels a subscription at the end of its period.
type fakePolarAPI struct {
	mu        sync.Mutex
	down      bool
	cancelled []string
}

func (f *fakePolarAPI) setDown(down bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.down = down
}

func (f *fakePolarAPI) cancels() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]string(nil), f.cancelled...)
}

func (f *fakePolarAPI) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	const prefix = "/v1/subscriptions/"
	if r.Method != http.MethodPatch || !strings.HasPrefix(r.URL.Path, prefix) || r.Header.Get("Authorization") != "Bearer polar-test" {
		http.NotFound(w, r)
		return
	}
	var body map[string]any
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body["cancel_at_period_end"] != true {
		http.Error(w, "bad body", http.StatusUnprocessableEntity)
		return
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.down {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	f.cancelled = append(f.cancelled, strings.TrimPrefix(r.URL.Path, prefix))
	_ = json.NewEncoder(w).Encode(map[string]any{"id": strings.TrimPrefix(r.URL.Path, prefix), "cancel_at_period_end": true})
}

type accountBillingFixture struct {
	router  http.Handler
	auth    *AuthHandler
	billing *services.BillingService
	polar   *fakePolarAPI
	repo    *repositories.BillingRepository
}

func newAccountBillingFixture(t *testing.T) accountBillingFixture {
	t.Helper()
	clearTables(t)
	_, err := testDB.Exec(context.Background(), "DELETE FROM billing_subscriptions")
	require.NoError(t, err)
	fake := &fakePolarAPI{}
	srv := httptest.NewServer(fake)
	t.Cleanup(srv.Close)
	repo := repositories.NewBillingRepository(testDB)
	billing := services.NewBillingService(repo, newTestGroupRepo(), newTestUserRepo(),
		polar.New(srv.URL, "polar-test"), nil, nil, services.BillingConfig{})
	router, auth := newAuthRouter(t)
	auth.userService.SetBillingStopper(billing)
	return accountBillingFixture{router: router, auth: auth, billing: billing, polar: fake, repo: repo}
}

func (f accountBillingFixture) subscribe(t *testing.T, userID uuid.UUID, subID string) {
	t.Helper()
	end := time.Now().Add(20 * 24 * time.Hour)
	_, err := f.repo.UpsertSubscription(context.Background(), &models.BillingSubscription{
		UserID: userID, Provider: "polar", ProviderSubscriptionID: subID, ProviderCustomerID: "cus_" + subID,
		ProductID: "prod", Status: models.SubscriptionStatusActive, AmountCents: 300, Currency: "eur",
		CurrentPeriodEnd: &end,
	})
	require.NoError(t, err)
}

func (f accountBillingFixture) cancelAtPeriodEnd(t *testing.T, subID string) bool {
	t.Helper()
	sub, err := f.repo.GetSubscriptionByProviderID(context.Background(), "polar", subID)
	require.NoError(t, err)
	return sub.CancelAtPeriodEnd
}

// Deleting an account ends its Polar subscription at the end of the paid
// period: no renewal is charged to a person who no longer has an account.
// Other people's subscriptions are left alone.
func TestDeletingAnAccountCancelsItsPolarSubscriptionAtPeriodEnd(t *testing.T) {
	f := newAccountBillingFixture(t)
	leaver := createTestUser(t, "leaver@example.com", "Password123!")
	stayer := createTestUser(t, "stayer@example.com", "Password123!")
	f.subscribe(t, leaver.ID, "sub_leaver")
	f.subscribe(t, stayer.ID, "sub_stayer")

	requireStatus(t, execRequest(t, f.router, "DELETE", "/api/v1/auth/me", nil, generateTestToken(leaver.ID)), http.StatusNoContent)
	f.auth.userService.Drain()

	require.Equal(t, []string{"sub_leaver"}, f.polar.cancels())
	require.True(t, f.cancelAtPeriodEnd(t, "sub_leaver"))
	require.False(t, f.cancelAtPeriodEnd(t, "sub_stayer"))
}

// Polar being down never blocks a deletion (Apple requires in-app deletion
// to just work), and the cancel is not lost: the scheduled sweep sends it
// once Polar answers again.
func TestAFailedPolarCancelNeitherBlocksDeletionNorIsLost(t *testing.T) {
	f := newAccountBillingFixture(t)
	leaver := createTestUser(t, "leaver@example.com", "Password123!")
	f.subscribe(t, leaver.ID, "sub_leaver")
	f.polar.setDown(true)

	requireStatus(t, execRequest(t, f.router, "DELETE", "/api/v1/auth/me", nil, generateTestToken(leaver.ID)), http.StatusNoContent)
	f.auth.userService.Drain()
	require.False(t, f.cancelAtPeriodEnd(t, "sub_leaver"))

	f.polar.setDown(false)
	require.NoError(t, f.billing.StopBillingOfDeletedAccounts(context.Background()))
	require.Equal(t, []string{"sub_leaver"}, f.polar.cancels())
	require.True(t, f.cancelAtPeriodEnd(t, "sub_leaver"))

	// Converged: a later sweep sends nothing more.
	require.NoError(t, f.billing.StopBillingOfDeletedAccounts(context.Background()))
	require.Len(t, f.polar.cancels(), 1)
}

// A guest retired after its recovery grace period stops being billed too.
func TestARetiredGuestsPolarSubscriptionIsCancelled(t *testing.T) {
	f := newAccountBillingFixture(t)
	guest := createTestUser(t, "guest@example.com", "Password123!")
	f.subscribe(t, guest.ID, "sub_guest")
	_, err := testDB.Exec(context.Background(), `
		UPDATE users SET is_guest = TRUE, is_active = FALSE, guest_locked_at = NOW() - INTERVAL '181 days'
		WHERE id = $1`, guest.ID)
	require.NoError(t, err)

	jobs.NewGuestCleanup(testDB, logger.New("test")).Run()
	require.NoError(t, f.billing.StopBillingOfDeletedAccounts(context.Background()))

	require.Equal(t, []string{"sub_guest"}, f.polar.cancels())
	require.True(t, f.cancelAtPeriodEnd(t, "sub_guest"))
}
