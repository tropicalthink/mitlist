package handlers

import (
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Cancelling a settlement the other person has already answered deletes
// nothing and says so with a 409, for a member and an admin alike: the app
// then drops its cancel and shows the answer. Before, a member's cancel was
// refused with a 403 (the app gave up and the settlement vanished from its
// list) and an admin's deleted the confirmed payment, moving the balance back.
func TestCancellingAnAnsweredSettlementIsAConflict(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok, memberTok := generateTestToken(h.admin.ID), generateTestToken(h.member.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)

	// The member records paying 20.00; the admin confirms it.
	code, byMember := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 2000, memberTok)
	require.Equal(t, http.StatusCreated, code)
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+byMember.ID.String()+"/confirm", nil, adminTok)
	requireStatus(t, rec, http.StatusOK)

	// The admin records paying the member 10.00; the member confirms.
	code, byAdmin := recordSettlement(t, router, h.group.ID, h.admin.ID, h.member.ID, 1000, adminTok)
	require.Equal(t, http.StatusCreated, code)
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+byAdmin.ID.String()+"/confirm", nil, memberTok)
	requireStatus(t, rec, http.StatusOK)

	// A third one the admin declines.
	code, declined := recordSettlement(t, router, h.group.ID, h.member.ID, h.admin.ID, 500, memberTok)
	require.Equal(t, http.StatusCreated, code)
	rec = execRequest(t, router, "POST", "/api/v1/finance/settlements/"+declined.ID.String()+"/decline", nil, adminTok)
	requireStatus(t, rec, http.StatusOK)

	before := financeSummary(t, router, h.group.ID, adminTok)

	for _, c := range []struct {
		name  string
		id    uuid.UUID
		token string
	}{
		{"member cancels a confirmed one", byMember.ID, memberTok},
		{"admin cancels a confirmed one", byAdmin.ID, adminTok},
		{"member cancels a declined one", declined.ID, memberTok},
	} {
		rec = execRequest(t, router, "DELETE", "/api/v1/finance/settlements/"+c.id.String(), nil, c.token)
		require.Equal(t, http.StatusConflict, rec.Code, c.name)
	}

	rec = execRequest(t, router, "GET", "/api/v1/finance/settlements?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var listed []models.Settlement
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 3, "nothing was deleted")
	require.Equal(t, before, financeSummary(t, router, h.group.ID, adminTok))
}
