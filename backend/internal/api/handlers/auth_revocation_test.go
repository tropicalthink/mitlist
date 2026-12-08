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
