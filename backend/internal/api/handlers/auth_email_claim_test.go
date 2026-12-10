package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Two people sign up with one address. The one who proves it owns the
// account, with the password they chose, and the other's code stops working.
func TestAuth_EmailProofGivesTheAccountToTheProver(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "victim@example.com"

	rec := execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": email, "password": "AttackerPass1!", "first_name": "A"}, "")
	requireStatus(t, rec, http.StatusAccepted)
	firstAnswer := signUpAnswer(t, rec)
	attackerCode := ms.verificationCodeFor(t, email)

	rec = execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": email, "password": "VictimPass2!", "first_name": "V"}, "")
	requireStatus(t, rec, http.StatusAccepted)
	require.Equal(t, firstAnswer, signUpAnswer(t, rec), "a second sign-up on an address answers like the first")
	victimCode := ms.verificationCodeFor(t, email)

	rec = execRequest(t, router, "POST", "/api/v1/auth/verify-email", map[string]any{"token": victimCode}, "")
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": "VictimPass2!"}, "")
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": "AttackerPass1!"}, "")
	require.NotEqual(t, http.StatusOK, rec.Code, "the other sign-up's password must not open the proven account")
	rec = execRequest(t, router, "POST", "/api/v1/auth/verify-email", map[string]any{"token": attackerCode}, "")
	require.NotEqual(t, http.StatusOK, rec.Code, "the other sign-up's code must not prove the address again")

	// An address that already has an account answers sign-up the same way.
	rec = execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": email, "password": "Another789!"}, "")
	requireStatus(t, rec, http.StatusAccepted)
	require.Equal(t, firstAnswer, signUpAnswer(t, rec))
}

// signUpAnswer is a sign-up's 202 with its claim reference reduced to its
// shape: every sign-up gets a fresh one, taken address or not.
func signUpAnswer(t *testing.T, rec *httptest.ResponseRecorder) map[string]any {
	t.Helper()
	var body map[string]any
	parseJSONResponse(t, rec, &body)
	ref, _ := body["claim"].(string)
	_, err := uuid.Parse(ref)
	require.NoError(t, err, "a sign-up answers with a claim reference")
	body["claim"] = "<uuid>"
	return body
}

// A guest claims someone else's address and never proves it. When the owner
// signs up and proves the address, they get an account of their own: not the
// guest's row, none of its households, and no reach for the guest's session.
func TestAuth_GuestClaimOnAnAddressGivesTheProverNothingOfTheGuest(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	groups, _ := newGroupRouter(t)
	const email = "victim2@example.com"

	rec := execRequest(t, router, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusCreated)
	var guest map[string]any
	parseJSONResponse(t, rec, &guest)
	guestAccess := guest["access_token"].(string)
	guestID := guest["user"].(map[string]any)["id"].(string)

	rec = execRequest(t, groups, "POST", "/api/v1/groups", map[string]any{"name": "Guest home"}, guestAccess)
	requireStatus(t, rec, http.StatusCreated)

	rec = execRequest(t, router, "POST", "/api/v1/auth/guest/convert", map[string]any{"email": email, "password": "AttackerPass1!", "first_name": "A", "last_name": "B"}, guestAccess)
	requireStatus(t, rec, http.StatusOK)
	var converted map[string]any
	parseJSONResponse(t, rec, &converted)
	guestRefresh := converted["refresh_token"].(string)

	rec = execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": email, "password": "VictimPass2!", "first_name": "V"}, "")
	requireStatus(t, rec, http.StatusAccepted)
	rec = execRequest(t, router, "POST", "/api/v1/auth/verify-email", map[string]any{"token": ms.verificationCodeFor(t, email)}, "")
	requireStatus(t, rec, http.StatusOK)
	var victim map[string]any
	parseJSONResponse(t, rec, &victim)
	victimAccess := victim["access_token"].(string)
	require.NotEqual(t, guestID, victim["user"].(map[string]any)["id"], "the prover must not be signed in to the guest's account")

	rec = execRequest(t, groups, "GET", "/api/v1/groups", nil, victimAccess)
	requireStatus(t, rec, http.StatusOK)
	var visible []map[string]any
	parseJSONResponse(t, rec, &visible)
	require.Empty(t, visible, "the prover must not see households the guest made")

	rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": "VictimPass2!"}, "")
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": "AttackerPass1!"}, "")
	require.NotEqual(t, http.StatusOK, rec.Code, "the guest's password must not open the proven account")

	rec = execRequest(t, router, "POST", "/api/v1/auth/token/refresh", map[string]any{"refresh_token": guestRefresh}, "")
	requireStatus(t, rec, http.StatusOK)
	var refreshed map[string]any
	parseJSONResponse(t, rec, &refreshed)
	rec = execRequest(t, router, "GET", "/api/v1/auth/me", nil, refreshed["access_token"].(string))
	requireStatus(t, rec, http.StatusOK)
	var me map[string]any
	parseJSONResponse(t, rec, &me)
	require.Equal(t, guestID, me["id"], "the guest's session stays on the guest")
	require.NotEqual(t, email, me["email"])
}

// A guest that proves its own address becomes a full account, and no session
// issued before the proof survives it.
func TestAuth_GuestUpgradeEndsSessionsFromBeforeTheProof(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "upgrade@example.com"

	rec := execRequest(t, router, "POST", "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusCreated)
	var guest map[string]any
	parseJSONResponse(t, rec, &guest)
	guestID := guest["user"].(map[string]any)["id"].(string)

	rec = execRequest(t, router, "POST", "/api/v1/auth/guest/convert", map[string]any{"email": email, "password": "GuestPass1!", "first_name": "G", "last_name": "U"}, guest["access_token"].(string))
	requireStatus(t, rec, http.StatusOK)
	var converted map[string]any
	parseJSONResponse(t, rec, &converted)

	rec = execRequest(t, router, "POST", "/api/v1/auth/verify-email", map[string]any{"token": ms.verificationCodeFor(t, email)}, "")
	requireStatus(t, rec, http.StatusOK)
	var session map[string]any
	parseJSONResponse(t, rec, &session)
	upgraded := session["user"].(map[string]any)
	require.Equal(t, guestID, upgraded["id"], "the guest keeps its account")
	require.Equal(t, email, upgraded["email"])
	require.Equal(t, false, upgraded["is_guest"])

	rec = execRequest(t, router, "POST", "/api/v1/auth/token/refresh", map[string]any{"refresh_token": converted["refresh_token"]}, "")
	requireStatus(t, rec, http.StatusUnauthorized)
}

// Before claims carried their own address, a sign-up or guest conversion
// wrote the address onto a row before it was proven. Such a row gives the
// address up to whoever proves it; a guest stays a guest with its own data.
func TestAuth_EmailProofReleasesAnUnprovenHolder(t *testing.T) {
	for _, guest := range []bool{false, true} {
		clearTables(t)
		router, _, ms := newAuthRouterWithMail(t)
		const email = "held@example.com"
		ctx := context.Background()
		holder := &models.User{ID: uuid.New(), Email: email, FirstName: "H", IsActive: true, IsGuest: guest}
		holder.PasswordHash, _ = newTestPasswordService().Hash("HolderPass1!")
		require.NoError(t, newTestUserRepo().Create(ctx, holder))

		rec := execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": email, "password": "OwnerPass2!"}, "")
		requireStatus(t, rec, http.StatusAccepted)
		rec = execRequest(t, router, "POST", "/api/v1/auth/verify-email", map[string]any{"token": ms.verificationCodeFor(t, email)}, "")
		requireStatus(t, rec, http.StatusOK)
		var owner map[string]any
		parseJSONResponse(t, rec, &owner)
		require.NotEqual(t, holder.ID.String(), owner["user"].(map[string]any)["id"])

		rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": "OwnerPass2!"}, "")
		requireStatus(t, rec, http.StatusOK)
		rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": "HolderPass1!"}, "")
		require.NotEqual(t, http.StatusOK, rec.Code)

		rec = execRequest(t, router, "GET", "/api/v1/auth/me", nil, generateTestToken(holder.ID))
		if guest {
			requireStatus(t, rec, http.StatusOK)
			var me map[string]any
			parseJSONResponse(t, rec, &me)
			require.Equal(t, true, me["is_guest"])
			require.NotEqual(t, email, me["email"])
		} else {
			requireStatus(t, rec, http.StatusUnauthorized)
		}
	}
}
