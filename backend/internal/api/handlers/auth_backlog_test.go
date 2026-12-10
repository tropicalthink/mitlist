package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/require"
)

// A guest's conversion names its claim, and the guest's verify step proves
// that conversion only: a code from someone else's sign-up on the same
// address does nothing there.
func TestAuth_GuestConversionVerifiesOnlyItsOwnClaim(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "guest-claim@example.com"

	rec := execRequest(t, router, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusCreated)
	var guest map[string]any
	parseJSONResponse(t, rec, &guest)
	guestID := guest["user"].(map[string]any)["id"].(string)

	rec = execRequest(t, router, "POST", "/api/v1/auth/guest/convert", map[string]any{"email": email, "password": "GuestPass1!", "first_name": "G", "last_name": "U"}, guest["access_token"].(string))
	requireStatus(t, rec, http.StatusOK)
	var converted map[string]any
	parseJSONResponse(t, rec, &converted)
	ref := claimRef(t, converted)
	require.NotEmpty(t, ref, "the conversion hands back its claim")
	guestCode := ms.verificationCodeFor(t, email)

	status, _ := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "OtherPass2!"})
	require.Equal(t, http.StatusAccepted, status)
	otherCode := ms.verificationCodeFor(t, email)

	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": otherCode}, ref))
	require.NotEqual(t, http.StatusOK, status, "another sign-up's code must not finish the guest's conversion")

	status, session := postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": guestCode}, ref))
	require.Equal(t, http.StatusOK, status)
	require.Equal(t, guestID, session["user"].(map[string]any)["id"], "the guest's own code upgrades the guest")
}

// Someone keeps signing up with another person's address. That spends their
// own budget: the owner's sign-up, from their own connection, still gets its
// code straight away.
func TestAuth_AStrangerCannotSpendTheOwnersCodeBudget(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "budget-owner@example.com"

	for range 4 {
		rec := execRequestFrom(t, router, "203.0.113.9", "/api/v1/auth/register", map[string]any{"email": email, "password": "StrangerPass1!"})
		requireStatus(t, rec, http.StatusAccepted)
	}
	before := len(ms.messages)

	rec := execRequestFrom(t, router, "198.51.100.20", "/api/v1/auth/register", map[string]any{"email": email, "password": "OwnerPass1!"})
	requireStatus(t, rec, http.StatusAccepted)
	var owner map[string]any
	parseJSONResponse(t, rec, &owner)
	require.Equal(t, before+1, len(ms.messages), "the owner's code was mailed")
	status, _ := postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": ms.verificationCodeFor(t, email)}, claimRef(t, owner)))
	require.Equal(t, http.StatusOK, status)

	// A password reset is budgeted the same way.
	for range 4 {
		rec := execRequestFrom(t, router, "203.0.113.9", "/api/v1/auth/password-reset", map[string]any{"email": email})
		require.Less(t, rec.Code, 300)
	}
	before = len(ms.messages)
	rec = execRequestFrom(t, router, "198.51.100.20", "/api/v1/auth/password-reset", map[string]any{"email": email})
	require.Less(t, rec.Code, 300)
	require.Equal(t, before+1, len(ms.messages), "the owner's reset code was mailed")
}

// execRequestFrom posts body as a client at ip.
func execRequestFrom(t *testing.T, handler http.Handler, ip, path string, body any) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	req := buildRequest(t, "POST", path, body, "")
	req.RemoteAddr = ip + ":40000"
	handler.ServeHTTP(rec, req)
	return rec
}
