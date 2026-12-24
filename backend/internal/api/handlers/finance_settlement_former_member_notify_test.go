package handlers

import (
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// A member says they paid someone who has since left. The receiver keeps
// their money (D-82) and is told; the longest-standing member, who may
// confirm in their place, is told too, so it never waits unseen.
func TestFinanceSettlementToFormerMemberTellsWhoCanConfirm(t *testing.T) {
	h := newFinanceHousehold(t)
	svc := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	sent := &capturingDispatcher{}
	svc.SetDispatcher(sent)
	router := chi.NewRouter()
	router.Use(testAuthMiddleware)
	router.Route("/api/v1", NewFinanceHandler(svc).RegisterRoutes)
	groups, _ := newGroupRouter(t)
	memberTok, otherTok := generateTestToken(h.member.ID), generateTestToken(h.other.ID)

	// The member owes the other member 30.00; the other member leaves.
	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.other.ID, "amount": 6000, "currency": "USD", "description": "Taxi",
		"split_user_ids": []uuid.UUID{h.member.ID, h.other.ID},
	}, otherTok)
	requireStatus(t, rec, http.StatusCreated)
	rec = execRequest(t, groups, "DELETE", "/api/v1/groups/"+h.group.ID.String()+"/members/"+h.other.ID.String(), nil, otherTok)
	requireStatus(t, rec, http.StatusNoContent)
	newsSaved(t)
	sent.sent = nil

	code, s := recordSettlement(t, router, h.group.ID, h.member.ID, h.other.ID, 3000, memberTok)
	require.Equal(t, http.StatusCreated, code)
	require.Equal(t, models.SettlementStatusPending, s.Status)

	newsSaved(t)
	require.Len(t, sent.sent, 2, "the receiver and the longest-standing member hear about it")
	require.Equal(t, []uuid.UUID{h.other.ID}, sent.sent[0].to)
	require.Equal(t, []uuid.UUID{h.admin.ID}, sent.sent[1].to)
	require.Equal(t, s.ID.String(), sent.sent[1].payload.ID)
	require.Equal(t, models.ScreenSettlements, sent.sent[1].payload.Screen)
	// In the reader's own language, like every other settlement notice.
	require.NotNil(t, sent.sent[1].payload.Copy)
	require.Equal(t, "settlement_counterparty_left", sent.sent[1].payload.Copy.Template)
	require.Equal(t, "3000", sent.sent[1].payload.Copy.Params["amount_minor"])

	// And the longest-standing member's confirmation is accepted.
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, generateTestToken(h.admin.ID))
	requireStatus(t, rec, http.StatusOK)
}

// Someone records paying a housemate, then moves out before the housemate
// answers. The answer is no longer theirs to hear: the household is not
// theirs any more, as the creation path already holds.
func TestFinanceSettlementAnswerSkipsARecorderWhoLeft(t *testing.T) {
	h := newFinanceHousehold(t)
	svc := services.NewFinanceService(newTestFinanceRepo(), newTestGroupRepo())
	sent := &capturingDispatcher{}
	svc.SetDispatcher(sent)
	router := chi.NewRouter()
	router.Use(testAuthMiddleware)
	router.Route("/api/v1", NewFinanceHandler(svc).RegisterRoutes)
	groups, _ := newGroupRouter(t)
	memberTok, otherTok := generateTestToken(h.member.ID), generateTestToken(h.other.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.other.ID, "amount": 6000, "currency": "USD", "description": "Taxi",
		"split_user_ids": []uuid.UUID{h.member.ID, h.other.ID},
	}, otherTok)
	requireStatus(t, rec, http.StatusCreated)
	code, s := recordSettlement(t, router, h.group.ID, h.member.ID, h.other.ID, 3000, memberTok)
	require.Equal(t, http.StatusCreated, code)
	rec = execRequest(t, groups, "DELETE", "/api/v1/groups/"+h.group.ID.String()+"/members/"+h.member.ID.String(), nil, memberTok)
	requireStatus(t, rec, http.StatusNoContent)
	newsSaved(t)
	sent.sent = nil

	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, otherTok)
	requireStatus(t, rec, http.StatusOK)
	for _, n := range sent.sent {
		require.NotContains(t, n.to, h.member.ID, "a recorder who moved out was told the answer")
	}
}
