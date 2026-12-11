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

// A member says they paid someone who has since left. Only the receiver or an
// admin may confirm that, and the receiver is gone, so the admins are told:
// nobody else would ever see it waiting.
func TestFinanceSettlementToFormerMemberTellsTheAdmins(t *testing.T) {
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
	sent.sent = nil

	code, s := recordSettlement(t, router, h.group.ID, h.member.ID, h.other.ID, 3000, memberTok)
	require.Equal(t, http.StatusCreated, code)
	require.Equal(t, models.SettlementStatusPending, s.Status)

	require.Len(t, sent.sent, 1, "the admin, who can confirm it, hears about it")
	require.Equal(t, []uuid.UUID{h.admin.ID}, sent.sent[0].to)
	require.Equal(t, s.ID.String(), sent.sent[0].payload.ID)
	require.Equal(t, models.ScreenSettlements, sent.sent[0].payload.Screen)
	// In the admin's own language, like every other settlement notice.
	require.NotNil(t, sent.sent[0].payload.Copy)
	require.Equal(t, "settlement_counterparty_left", sent.sent[0].payload.Copy.Template)
	require.Equal(t, "3000", sent.sent[0].payload.Copy.Params["amount_minor"])

	// And the admin's confirmation is accepted.
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, generateTestToken(h.admin.ID))
	requireStatus(t, rec, http.StatusOK)
}
