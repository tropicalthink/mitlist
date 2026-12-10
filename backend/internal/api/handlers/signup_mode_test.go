package handlers

import (
	"net/http"
	"strings"
	"testing"
)

func registerBody(email, invite string) map[string]any {
	body := map[string]any{"email": email, "password": "long enough pass", "first_name": "N"}
	if invite != "" {
		body["invite_code"] = invite
	}
	return body
}

// SIGNUP_MODE=invite: the first account gets in, then only someone with a
// household invite code that still works.
func TestSignupMode_InviteOnly(t *testing.T) {
	clearTables(t)
	cfg := *testCfg
	cfg.SignupMode = "invite"
	router, _, _ := newAuthRouterWithConfig(t, &cfg)

	rec := execRequest(t, router, "POST", "/api/v1/auth/register", registerBody("first@example.com", ""), "")
	requireStatus(t, rec, http.StatusAccepted)

	owner := createTestUser(t, "owner@example.com", "long enough pass")
	rec = execRequest(t, router, "POST", "/api/v1/auth/register", registerBody("stranger@example.com", ""), "")
	requireStatus(t, rec, http.StatusForbidden)
	rec = execRequest(t, router, "POST", "/api/v1/auth/register", registerBody("stranger@example.com", "NOTACODE"), "")
	requireStatus(t, rec, http.StatusForbidden)

	groups, _ := newGroupRouter(t)
	token := generateTestToken(owner.ID)
	code := mintInviteViaAPI(t, groups, token, createGroupViaAPI(t, groups, token, "Home"))
	rec = execRequest(t, router, "POST", "/api/v1/auth/register", registerBody("housemate@example.com", strings.ToLower(code)), "")
	requireStatus(t, rec, http.StatusAccepted)

	// Signing in is never affected.
	rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": "owner@example.com", "password": "long enough pass"}, "")
	requireStatus(t, rec, http.StatusOK)
}

// SIGNUP_MODE=closed: the first account gets in, then nobody new, invite or
// not.
func TestSignupMode_Closed(t *testing.T) {
	clearTables(t)
	cfg := *testCfg
	cfg.SignupMode = "closed"
	router, _, _ := newAuthRouterWithConfig(t, &cfg)

	rec := execRequest(t, router, "POST", "/api/v1/auth/register", registerBody("first@example.com", ""), "")
	requireStatus(t, rec, http.StatusAccepted)

	owner := createTestUser(t, "owner@example.com", "long enough pass")
	groups, _ := newGroupRouter(t)
	token := generateTestToken(owner.ID)
	code := mintInviteViaAPI(t, groups, token, createGroupViaAPI(t, groups, token, "Home"))
	rec = execRequest(t, router, "POST", "/api/v1/auth/register", registerBody("housemate@example.com", code), "")
	requireStatus(t, rec, http.StatusForbidden)
}
