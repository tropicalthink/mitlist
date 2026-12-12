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

// seedChoreWithSubtasks makes a chore with the given subtasks, added in order
// through the API as the app adds them.
func seedChoreWithSubtasks(t *testing.T, router http.Handler, token string, userID uuid.UUID, titles ...string) (uuid.UUID, []models.ChoreSubtask) {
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
	chore := &models.Chore{
		ID:           uuid.New(),
		GroupID:      group.ID,
		Name:         "Clean the kitchen",
		RotationType: "round_robin",
		Frequency:    "weekly",
		IsActive:     true,
		CreatedAt:    time.Now().UTC(),
		UpdatedAt:    time.Now().UTC(),
	}
	require.NoError(t, newTestChoreRepo().CreateChore(ctx, chore))
	var subtasks []models.ChoreSubtask
	for _, title := range titles {
		rec := execRequest(t, router, "POST", "/api/v1/chores/"+chore.ID.String()+"/subtasks", map[string]any{"title": title}, token)
		requireStatus(t, rec, http.StatusCreated)
		var s models.ChoreSubtask
		parseJSONResponse(t, rec, &s)
		subtasks = append(subtasks, s)
	}
	return chore.ID, subtasks
}

func readSubtasks(t *testing.T, router http.Handler, token string, choreID uuid.UUID) (titles []string, ticked map[string]bool) {
	t.Helper()
	rec := execRequest(t, router, "GET", "/api/v1/chores/"+choreID.String()+"/subtasks", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var subtasks []models.ChoreSubtask
	parseJSONResponse(t, rec, &subtasks)
	ticked = map[string]bool{}
	for _, s := range subtasks {
		titles = append(titles, s.Title)
		ticked[s.Title] = s.Completed
	}
	return titles, ticked
}

// Ticking a subtask sends {"completed": true} only. It must not move the
// subtask to the top (an absent position read as 0) and must tick only it.
func TestChore_UpdateSubtask_TickKeepsOrder(t *testing.T) {
	clearTables(t)
	router, _ := newChoreRouter(t)
	user := createTestUser(t, "subtasktick@example.com", "Password123!")
	token := generateTestToken(user.ID)
	choreID, subtasks := seedChoreWithSubtasks(t, router, token, user.ID, "Wipe counters", "Empty bin", "Mop floor")

	rec := execRequest(t, router, "PATCH", "/api/v1/chores/subtasks/"+subtasks[2].ID.String(), map[string]any{"completed": true}, token)
	requireStatus(t, rec, http.StatusOK)

	titles, ticked := readSubtasks(t, router, token, choreID)
	require.Equal(t, []string{"Wipe counters", "Empty bin", "Mop floor"}, titles, "ticking keeps the order")
	require.Equal(t, map[string]bool{"Wipe counters": false, "Empty bin": false, "Mop floor": true}, ticked)
}

// Renaming a ticked subtask sends {"title": ...} only. It must not untick it
// (an absent completed read as false).
func TestChore_UpdateSubtask_RenameKeepsTick(t *testing.T) {
	clearTables(t)
	router, _ := newChoreRouter(t)
	user := createTestUser(t, "subtaskrename@example.com", "Password123!")
	token := generateTestToken(user.ID)
	choreID, subtasks := seedChoreWithSubtasks(t, router, token, user.ID, "Wipe counters", "Empty bin")
	url := "/api/v1/chores/subtasks/" + subtasks[1].ID.String()

	rec := execRequest(t, router, "PATCH", url, map[string]any{"completed": true}, token)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, "PATCH", url, map[string]any{"title": "Take out the bins"}, token)
	requireStatus(t, rec, http.StatusOK)
	var answer models.ChoreSubtask
	parseJSONResponse(t, rec, &answer)
	require.True(t, answer.Completed, "the answer to a rename")

	titles, ticked := readSubtasks(t, router, token, choreID)
	require.Equal(t, []string{"Wipe counters", "Take out the bins"}, titles)
	require.True(t, ticked["Take out the bins"], "the rename keeps the tick")
}
