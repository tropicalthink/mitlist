package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func expenseEdits(t *testing.T, tok, groupID, expenseID string) []models.ActivityEvent {
	t.Helper()
	rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, "/api/v1/activity?group_id="+groupID+"&limit=50", nil, tok)
	requireStatus(t, rec, http.StatusOK)
	var feed struct {
		Events []models.ActivityEvent `json:"events"`
	}
	parseJSONResponse(t, rec, &feed)
	var edits []models.ActivityEvent
	for _, e := range feed.Events {
		if e.Type == models.ActivityTypeExpenseEdited && e.EntityId == expenseID {
			edits = append(edits, e)
		}
	}
	return edits
}

// Every expense edit shows in the household's activity (D-22): who changed
// which expense and what, with the amount before and after. A save that
// changes nothing is not news.
func TestExpenseEditShowsInActivityFeed(t *testing.T) {
	clearTables(t)
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)
	memberTok := generateTestToken(h.member.ID)
	exp := splitMathCreate(t, router, adminTok, h, map[string]any{
		"amount": 10000, "description": "Groceries", "split_user_ids": []string{h.admin.ID.String(), h.member.ID.String()},
	})
	path := "/api/v1/expenses/" + exp.ID.String()

	assert.Empty(t, expenseEdits(t, adminTok, h.group.ID.String(), exp.ID.String()), "creating is not an edit")

	rec := execRequest(t, router, "PATCH", path, map[string]any{"amount": 12500, "description": "Groceries and wine"}, memberTok)
	requireStatus(t, rec, http.StatusOK)

	edits := expenseEdits(t, adminTok, h.group.ID.String(), exp.ID.String())
	require.Len(t, edits, 1)
	e := edits[0]
	assert.Equal(t, "Groceries and wine", e.Title)
	assert.Equal(t, "expense", e.EntityType)
	require.NotNil(t, e.UserID)
	assert.Equal(t, h.member.ID, *e.UserID, "the editor, not the payer")
	require.NotNil(t, e.Change)
	assert.ElementsMatch(t, []string{"amount", "description"}, e.Change.Changed)
	assert.Equal(t, int64(10000), e.Change.AmountBefore)
	assert.Equal(t, int64(12500), e.Change.AmountAfter)
	assert.Equal(t, "USD", e.Change.Currency)

	rec = execRequest(t, router, "PATCH", path, map[string]any{"amount": 12500}, memberTok)
	requireStatus(t, rec, http.StatusOK)
	assert.Len(t, expenseEdits(t, adminTok, h.group.ID.String(), exp.ID.String()), 1, "an unchanged save adds nothing")

	rec = execRequest(t, router, "PATCH", path, map[string]any{"notes": "receipt in the drawer"}, adminTok)
	requireStatus(t, rec, http.StatusOK)
	edits = expenseEdits(t, adminTok, h.group.ID.String(), exp.ID.String())
	require.Len(t, edits, 2)
	require.NotNil(t, edits[0].Change)
	assert.Equal(t, []string{"notes"}, edits[0].Change.Changed)
	assert.Equal(t, int64(12500), edits[0].Change.AmountBefore)
	assert.Equal(t, int64(12500), edits[0].Change.AmountAfter)
}
