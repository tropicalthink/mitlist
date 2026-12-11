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

// seedTypedList makes a household with the user in it and one list of type
// listType, straight through the repositories.
func seedTypedList(t *testing.T, userID uuid.UUID, listType string) *models.List {
	t.Helper()
	ctx := context.Background()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: userID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, userID, "admin")
	list := &models.List{
		ID:        uuid.New(),
		GroupID:   group.ID,
		Name:      "Groceries",
		Type:      listType,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, newTestListRepo().CreateList(ctx, list))
	return list
}

// The app renames a list with {"name": ...} only. The rename must not take
// the list's type away: a shopping list that came back with type "" stopped
// being a shopping list on every device (and on the home screen widget).
func TestList_UpdateList_RenameKeepsType(t *testing.T) {
	for _, listType := range []string{"shopping", "todo", "custom"} {
		t.Run(listType, func(t *testing.T) {
			clearTables(t)
			router, _ := newListRouter(t)
			user := createTestUser(t, "renametype@example.com", "Password123!")
			token := generateTestToken(user.ID)
			list := seedTypedList(t, user.ID, listType)
			url := "/api/v1/lists/" + list.ID.String()

			rec := execRequest(t, router, "PATCH", url, map[string]any{"name": "Weekly shop"}, token)
			requireStatus(t, rec, http.StatusOK)
			var answer models.List
			parseJSONResponse(t, rec, &answer)
			require.Equal(t, "Weekly shop", answer.Name)
			require.Equal(t, listType, answer.Type, "the answer to a rename")

			rec = execRequest(t, router, "GET", url, nil, token)
			requireStatus(t, rec, http.StatusOK)
			var got models.List
			parseJSONResponse(t, rec, &got)
			require.Equal(t, "Weekly shop", got.Name)
			require.Equal(t, listType, got.Type, "the list as read back after a rename")

			rec = execRequest(t, router, "PATCH", url, map[string]any{"name": "Weekly shop", "type": ""}, token)
			requireStatus(t, rec, http.StatusOK)
			parseJSONResponse(t, rec, &answer)
			require.Equal(t, listType, answer.Type, "an empty type is no type")
		})
	}
}

// A type change names one of the kinds the app knows; anything else is
// refused and the list keeps its type.
func TestList_UpdateList_TypeChangeAndUnknownType(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "changetype@example.com", "Password123!")
	token := generateTestToken(user.ID)
	list := seedTypedList(t, user.ID, "shopping")
	url := "/api/v1/lists/" + list.ID.String()

	rec := execRequest(t, router, "PATCH", url, map[string]any{"name": "Chores", "type": "todo"}, token)
	requireStatus(t, rec, http.StatusOK)
	var answer models.List
	parseJSONResponse(t, rec, &answer)
	require.Equal(t, "todo", answer.Type)

	rec = execRequest(t, router, "PATCH", url, map[string]any{"name": "Chores", "type": "banana"}, token)
	requireStatus(t, rec, http.StatusBadRequest)

	rec = execRequest(t, router, "GET", url, nil, token)
	requireStatus(t, rec, http.StatusOK)
	var got models.List
	parseJSONResponse(t, rec, &got)
	require.Equal(t, "todo", got.Type, "a refused change leaves the type")
}
