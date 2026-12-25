package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Signing out everywhere ends a person's integration credentials too, not
// only their app sessions and widget credentials.
func TestAuth_PasswordChangeEndsIntegrationCredentials(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	auth, _ := newAuthRouter(t)
	router := newWidgetRouter(t)
	user := createTestUser(t, "integrator@example.com", "OldPassword123!")
	session := generateTestToken(user.ID)

	now := time.Now().UTC()
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, user.ID, "admin")
	list := &models.List{ID: uuid.New(), GroupID: group.ID, Name: "Groceries", Type: "shopping", CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestListRepo().CreateList(ctx, list))

	rec := execRequest(t, router, http.MethodPost, "/api/v1/auth/integration-credentials", map[string]any{
		"name": "Home Assistant", "group_ids": []uuid.UUID{group.ID}, "scopes": []string{"*"},
	}, session)
	requireStatus(t, rec, http.StatusCreated)
	var created struct {
		Token string `json:"token"`
	}
	parseJSONResponse(t, rec, &created)
	listPath := "/api/v1/lists/" + list.ID.String()
	headers := map[string]string{"X-Mitlist-Group-ID": group.ID.String()}
	rec = widgetRequest(t, router, http.MethodGet, listPath, "", created.Token, headers)
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, auth, http.MethodPost, "/api/v1/auth/change-password", map[string]any{
		"old_password": "OldPassword123!", "new_password": "NewPassword456!",
	}, session)
	requireStatus(t, rec, http.StatusOK)

	rec = widgetRequest(t, router, http.MethodGet, listPath, "", created.Token, headers)
	requireStatus(t, rec, http.StatusUnauthorized)
}

// atStartOfSecond waits for the clock to turn a second, so a token issued now
// and a sign-out a few hundred milliseconds later share that second: the case
// a whole-second comparison gets wrong.
func atStartOfSecond() {
	time.Sleep(time.Second - time.Duration(time.Now().Nanosecond()))
}

// Every flow that signs out everywhere hands back a new session. That session
// works at once, and a token issued before the sign-out, even earlier in the
// same second, does not.
func TestAuth_SessionIssuedRightAfterASignOutWorks(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	router, _, ms := newAuthRouterWithMail(t)
	me := func(access any) int {
		return execRequest(t, router, http.MethodGet, "/api/v1/auth/me", nil, access.(string)).Code
	}
	var session map[string]any

	// Change password.
	user := createTestUser(t, "change@example.com", "OldPassword123!")
	atStartOfSecond()
	before := generateTestToken(user.ID)
	rec := execRequest(t, router, http.MethodPost, "/api/v1/auth/change-password", map[string]any{"old_password": "OldPassword123!", "new_password": "NewPassword456!"}, before)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &session)
	require.Equal(t, http.StatusOK, me(session["access_token"]), "change-password's session")
	require.Equal(t, http.StatusUnauthorized, me(before))

	// Reset the password.
	user = createTestUser(t, "reset2@example.com", "OldPassword123!")
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/password-reset", map[string]any{"email": "reset2@example.com"}, "")
	requireStatus(t, rec, http.StatusAccepted)
	atStartOfSecond()
	before = generateTestToken(user.ID)
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/password-reset/confirm", map[string]any{"token": ms.resetCodeFor(t, "reset2@example.com"), "new_password": "NewPassword456!"}, "")
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &session)
	require.Equal(t, http.StatusOK, me(session["access_token"]), "reset-confirm's session")
	require.Equal(t, http.StatusUnauthorized, me(before))

	// Convert a guest, then prove its address.
	atStartOfSecond()
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/guest", nil, "")
	requireStatus(t, rec, http.StatusCreated)
	parseJSONResponse(t, rec, &session)
	before = session["access_token"].(string)
	guestID := uuid.MustParse(session["user"].(map[string]any)["id"].(string))
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/guest/convert", map[string]any{"email": "convert@example.com", "password": "GuestPass1!", "first_name": "G", "last_name": "U"}, before)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &session)
	require.Equal(t, http.StatusOK, me(session["access_token"]), "guest-convert's session")
	require.Equal(t, http.StatusOK, me(before), "the phone whose answer got lost stays signed in; the code ends it")
	atStartOfSecond()
	before = generateTestToken(guestID)
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/verify-email", map[string]any{"token": ms.verificationCodeFor(t, "convert@example.com")}, "")
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &session)
	require.Equal(t, http.StatusOK, me(session["access_token"]), "verify-email's session for an upgraded guest")
	require.Equal(t, http.StatusUnauthorized, me(before))

	// Claim an account that has no password yet.
	unclaimed := &models.User{ID: uuid.New(), Email: "claim@example.com", IsActive: true, IsVerified: true}
	require.NoError(t, newTestUserRepo().Create(ctx, unclaimed))
	atStartOfSecond()
	before = generateTestToken(unclaimed.ID)
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/claim-account", map[string]any{"password": "ClaimPass1!", "first_name": "C", "last_name": "A"}, before)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &session)
	require.Equal(t, http.StatusOK, me(session["access_token"]), "claim-account's session")
	require.Equal(t, http.StatusUnauthorized, me(before))
}
