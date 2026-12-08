package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

func financeSummary(t *testing.T, router http.Handler, groupID uuid.UUID, token string) map[uuid.UUID]int64 {
	t.Helper()
	rec := execRequest(t, router, "GET", "/api/v1/finance/summary?group_id="+groupID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var s models.FinanceSummary
	parseJSONResponse(t, rec, &s)
	out := map[uuid.UUID]int64{}
	for _, b := range s.Balances {
		out[b.UserID] = b.Total
	}
	return out
}

func recordSettlement(t *testing.T, router http.Handler, groupID, from, to uuid.UUID, amount int64, token string) (int, models.Settlement) {
	t.Helper()
	rec := execRequest(t, router, "POST", "/api/v1/finance/settlements", map[string]any{
		"group_id": groupID, "from_user_id": from, "to_user_id": to, "amount": amount,
	}, token)
	var s models.Settlement
	if rec.Code == http.StatusCreated {
		parseJSONResponse(t, rec, &s)
	}
	return rec.Code, s
}

// Someone who leaves a household keeps their balance in it, so whoever stayed
// can still settle up with them. With the counterparty gone, the receiver's
// word or an admin's confirms the payment. Nobody who never belonged to the
// household can be named.
func TestSettlingUpWithSomeoneWhoLeft(t *testing.T) {
	router, _ := newFinanceRouter(t)
	groups, _ := newGroupRouter(t)
	h := newFinanceHousehold(t)
	adminTok, memberTok, otherTok := generateTestToken(h.admin.ID), generateTestToken(h.member.ID), generateTestToken(h.other.ID)

	// The member owes the admin 50.00; the other member owes the member 30.00.
	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	rec = execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.member.ID, "amount": 6000, "currency": "USD", "description": "Taxi",
		"split_user_ids": []uuid.UUID{h.member.ID, h.other.ID},
	}, memberTok)
	requireStatus(t, rec, http.StatusCreated)

	// The admin records 30.00 of the member's debt as paid; the member leaves before confirming it.
	code, pending := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 3000, adminTok)
	require.Equal(t, http.StatusCreated, code)
	require.Equal(t, models.SettlementStatusPending, pending.Status)

	rec = execRequest(t, groups, "DELETE", "/api/v1/groups/"+h.group.ID.String()+"/members/"+h.member.ID.String(), nil, memberTok)
	requireStatus(t, rec, http.StatusNoContent)

	// The admin, who received the money, confirms it in the member's place.
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+pending.ID.String()+"/confirm", nil, adminTok)
	requireStatus(t, rec, http.StatusOK)

	// The rest, recorded by the receiver, stands at once: nobody is left to confirm it.
	code, rest := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 2000, adminTok)
	require.Equal(t, http.StatusCreated, code)
	require.Equal(t, models.SettlementStatusConfirmed, rest.Status)

	// The other member says they paid the member who left: an admin confirms it, not the payer.
	code, paid := recordSettlement(t, router, h.group.ID, h.other.ID, h.member.ID, 3000, otherTok)
	require.Equal(t, http.StatusCreated, code)
	require.Equal(t, models.SettlementStatusPending, paid.Status)
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+paid.ID.String()+"/confirm", nil, otherTok)
	requireStatus(t, rec, http.StatusForbidden)
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+paid.ID.String()+"/confirm", nil, adminTok)
	requireStatus(t, rec, http.StatusOK)

	balances := financeSummary(t, router, h.group.ID, adminTok)
	require.Equal(t, int64(0), balances[h.admin.ID])
	require.Equal(t, int64(0), balances[h.member.ID])
	require.Equal(t, int64(0), balances[h.other.ID])

	// Someone who never belonged to the household cannot be named.
	code, _ = recordSettlement(t, router, h.group.ID, h.stranger.ID, h.admin.ID, 1000, adminTok)
	require.Equal(t, http.StatusBadRequest, code)
}

// settlementReadHook is the finance store with one interleaving: right after
// the next read of a settlement, onRead runs, as if another request landed
// between that read and whatever the reader does next.
type settlementReadHook struct {
	*repositories.FinanceRepo
	onRead func()
}

func (r *settlementReadHook) GetSettlementByID(ctx context.Context, id uuid.UUID) (*models.Settlement, error) {
	s, err := r.FinanceRepo.GetSettlementByID(ctx, id)
	if hook := r.onRead; hook != nil {
		r.onRead = nil
		hook()
	}
	return s, err
}

// A cancel that read the settlement while it was still pending must not
// delete it once the counterparty has confirmed it in the meantime.
func TestCancelDoesNotDeleteASettlementConfirmedMeanwhile(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok, memberTok := generateTestToken(h.admin.ID), generateTestToken(h.member.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	code, s := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 5000, memberTok)
	require.Equal(t, http.StatusCreated, code)

	store := &settlementReadHook{FinanceRepo: newTestFinanceRepo()}
	racing := chi.NewRouter()
	racing.Use(testAuthMiddleware)
	racing.Route("/api/v1", NewFinanceHandler(services.NewFinanceService(store, newTestGroupRepo())).RegisterRoutes)
	store.onRead = func() {
		rec := execRequest(t, router, "POST", "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, adminTok)
		requireStatus(t, rec, http.StatusOK)
	}

	rec = execRequest(t, racing, "DELETE", "/api/v1/finance/settlements/"+s.ID.String(), nil, memberTok)
	requireStatus(t, rec, http.StatusConflict)

	rec = execRequest(t, router, "GET", "/api/v1/finance/settlements?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var listed []models.Settlement
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 1)
	require.Equal(t, models.SettlementStatusConfirmed, listed[0].Status)
	require.Equal(t, int64(0), financeSummary(t, router, h.group.ID, adminTok)[h.member.ID])
}
