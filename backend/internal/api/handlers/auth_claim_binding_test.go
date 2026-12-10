package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"
)

// claimRef reads the reference to a pending claim from a response body: the
// 202 of a sign-up, or the 403 of a sign-in to a sign-up still waiting for
// its code.
func claimRef(t *testing.T, body map[string]any) string {
	t.Helper()
	ref, _ := body["claim"].(string)
	return ref
}

// withClaim adds the claim reference to a request body when there is one, so
// against a server that hands none back the request is what an older app sends.
func withClaim(body map[string]any, ref string) map[string]any {
	if ref != "" {
		body["claim"] = ref
	}
	return body
}

func postJSON(t *testing.T, router http.Handler, path string, body map[string]any) (int, map[string]any) {
	t.Helper()
	rec := execRequest(t, router, "POST", path, body, "")
	var out map[string]any
	parseJSONResponse(t, rec, &out)
	return rec.Code, out
}

// Someone else signs up with the victim's address after the victim did. The
// victim asks for a new code from their own verify screen: the code that
// arrives proves the victim's sign-up, with the victim's password, and the
// other sign-up's password opens nothing.
func TestAuth_ResendFromAVerifyScreenRenewsOnlyThatSignUp(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "victim@example.com"

	status, victim := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusAccepted, status)
	status, _ = postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "AttackerPass2!"})
	require.Equal(t, http.StatusAccepted, status)

	status, _ = postJSON(t, router, "/api/v1/auth/verify-email/resend", withClaim(map[string]any{"email": email}, claimRef(t, victim)))
	require.Equal(t, http.StatusOK, status)
	code := ms.verificationCodeFor(t, email)

	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": code}, claimRef(t, victim)))
	require.Equal(t, http.StatusOK, status)

	status, _ = postJSON(t, router, "/api/v1/auth/login", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusOK, status, "the victim's own password must open the account their resent code proved")
	status, _ = postJSON(t, router, "/api/v1/auth/login", map[string]any{"email": email, "password": "AttackerPass2!"})
	require.NotEqual(t, http.StatusOK, status, "the other sign-up's password must open nothing")
}

// The other sign-up's code also lands in the victim's inbox. Typed on the
// victim's verify screen, it proves nothing.
func TestAuth_VerifyFromAVerifyScreenAcceptsOnlyThatSignUpsCode(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "victim@example.com"

	status, victim := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusAccepted, status)
	victimCode := ms.verificationCodeFor(t, email)
	status, _ = postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "AttackerPass2!"})
	require.Equal(t, http.StatusAccepted, status)
	attackerCode := ms.verificationCodeFor(t, email)

	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": attackerCode}, claimRef(t, victim)))
	require.NotEqual(t, http.StatusOK, status, "another sign-up's code must not sign the victim in to that sign-up")

	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": victimCode}, claimRef(t, victim)))
	require.Equal(t, http.StatusOK, status)
	status, _ = postJSON(t, router, "/api/v1/auth/login", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusOK, status)
}

// Someone who closed the app before entering their code signs in with the
// password they chose. The refusal names their sign-up, so the code their
// verify sheet asks for is theirs even when another sign-up came later.
func TestAuth_SignInToAPendingSignUpResendsThatSignUp(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)
	const email = "victim@example.com"

	status, _ := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusAccepted, status)
	status, _ = postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": email, "password": "AttackerPass2!"})
	require.Equal(t, http.StatusAccepted, status)

	status, refusal := postJSON(t, router, "/api/v1/auth/login", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusForbidden, status)
	require.Equal(t, "email_unverified", refusal["error"])

	status, _ = postJSON(t, router, "/api/v1/auth/verify-email/resend", withClaim(map[string]any{"email": email}, claimRef(t, refusal)))
	require.Equal(t, http.StatusOK, status)
	status, _ = postJSON(t, router, "/api/v1/auth/verify-email", withClaim(map[string]any{"token": ms.verificationCodeFor(t, email)}, claimRef(t, refusal)))
	require.Equal(t, http.StatusOK, status)

	status, _ = postJSON(t, router, "/api/v1/auth/login", map[string]any{"email": email, "password": "VictimPass1!"})
	require.Equal(t, http.StatusOK, status, "the person who signed in must end up with their own password")
}

// Builds from before claim references resend by address alone. With one
// sign-up waiting on the address that still works; with two it cannot know
// whose screen asked, so it sends nothing rather than another person's code.
func TestAuth_ResendByAddressAloneNeverPicksBetweenSignUps(t *testing.T) {
	clearTables(t)
	router, _, ms := newAuthRouterWithMail(t)

	const single = "single@example.com"
	status, _ := postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": single, "password": "VictimPass1!"})
	require.Equal(t, http.StatusAccepted, status)
	sent := len(ms.messages)
	status, _ = postJSON(t, router, "/api/v1/auth/verify-email/resend", map[string]any{"email": single})
	require.Equal(t, http.StatusOK, status)
	require.Len(t, ms.messages, sent+1, "one sign-up waiting: the old resend still sends its code")

	const shared = "shared@example.com"
	status, _ = postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": shared, "password": "VictimPass1!"})
	require.Equal(t, http.StatusAccepted, status)
	status, _ = postJSON(t, router, "/api/v1/auth/register", map[string]any{"email": shared, "password": "AttackerPass2!"})
	require.Equal(t, http.StatusAccepted, status)
	sent = len(ms.messages)
	status, _ = postJSON(t, router, "/api/v1/auth/verify-email/resend", map[string]any{"email": shared})
	require.Equal(t, http.StatusOK, status)
	require.Len(t, ms.messages, sent, "two sign-ups waiting: resend by address alone must not pick one")
}
