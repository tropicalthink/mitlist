package handlers

import (
	"net/http"
	"testing"
)

// D-23: a new password needs at least 10 characters and nothing else; a
// shorter password chosen under the old rule still signs in.
func TestAuth_PasswordRuleIsLengthOnly(t *testing.T) {
	clearTables(t)
	router, _, _ := newAuthRouterWithMail(t)

	rec := execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": "nine@example.com", "password": "Passw0rd!", "first_name": "N"}, "")
	requireStatus(t, rec, http.StatusBadRequest)

	rec = execRequest(t, router, "POST", "/api/v1/auth/register", map[string]any{"email": "plain@example.com", "password": "plainwordsonly", "first_name": "P"}, "")
	requireStatus(t, rec, http.StatusAccepted)

	createTestUser(t, "old@example.com", "Ab1!efgh")
	rec = execRequest(t, router, "POST", "/api/v1/auth/login", map[string]any{"email": "old@example.com", "password": "Ab1!efgh"}, "")
	requireStatus(t, rec, http.StatusOK)
}
