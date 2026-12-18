package handlers

import (
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// Someone removed from a household, or leaving it, in the middle of a
// shopping trip no longer shows to it as shopping.
func TestShoppingPresenceEndsWithTheMembership(t *testing.T) {
	h := newFinanceHousehold(t)
	hub := sse.New()
	svc := services.NewGroupService(newTestGroupRepo(), newTestUserRepo())
	svc.SetHub(hub)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", NewGroupHandler(svc).RegisterRoutes)
	group := h.group.ID.String()
	hub.SetShopping(group, h.member.ID.String(), []string{"l1"})
	hub.SetShopping(group, h.other.ID.String(), []string{"l1"})

	rec := execRequest(t, r, "DELETE", "/api/v1/groups/"+group+"/members/"+h.member.ID.String(), nil, generateTestToken(h.admin.ID))
	requireStatus(t, rec, http.StatusNoContent)
	rec = execRequest(t, r, "DELETE", "/api/v1/groups/"+group+"/members/"+h.other.ID.String(), nil, generateTestToken(h.other.ID))
	requireStatus(t, rec, http.StatusNoContent)

	require.Empty(t, hub.Shoppers(group), "a former member still shows as shopping")
}

// A household deleted in the middle of a shopping trip leaves nothing of it
// in the hub's memory.
func TestShoppingPresenceEndsWithTheHousehold(t *testing.T) {
	h := newFinanceHousehold(t)
	hub := sse.New()
	svc := services.NewGroupService(newTestGroupRepo(), newTestUserRepo())
	svc.SetHub(hub)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", NewGroupHandler(svc).RegisterRoutes)
	group := h.group.ID.String()
	// Only its last member deletes a household (D-82).
	execSQL(t, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id <> $2`, h.group.ID, h.admin.ID)
	hub.SetShopping(group, h.member.ID.String(), []string{"l1"})
	hub.SetShopping(group, h.admin.ID.String(), []string{"l1"})

	rec := execRequest(t, r, "DELETE", "/api/v1/groups/"+group, nil, generateTestToken(h.admin.ID))
	require.Less(t, rec.Code, 300, rec.Body.String())

	require.Empty(t, hub.Shoppers(group), "a deleted household's shoppers are still held")
}
