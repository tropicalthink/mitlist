package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func feedFor(t *testing.T, group, tok, include string) []models.ActivityEvent {
	t.Helper()
	rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet,
		"/api/v1/activity?group_id="+group+"&limit=50&include="+include, nil, tok)
	requireStatus(t, rec, http.StatusOK)
	var body struct {
		Events []models.ActivityEvent `json:"events"`
	}
	parseJSONResponse(t, rec, &body)
	return body.Events
}

func typesOf(events []models.ActivityEvent) map[models.ActivityType]int {
	out := map[models.ActivityType]int{}
	for _, e := range events {
		out[e.Type]++
	}
	return out
}

// Time away is household news (plans/072 ripples): setting it writes a
// member_away line, sent only to an app that asks for it, with the first
// day in context and the last as due_at.
func TestActivity_TimeAwayIsHouseholdNews(t *testing.T) {
	w := newChoreTurnsWorld(t)
	res := w.setAway(t, w.bob, awayDay(1), awayDay(5))
	require.Equal(t, http.StatusOK, res.StatusCode)

	older := typesOf(feedFor(t, w.group.ID.String(), w.tok, "household,member_merge"))
	require.Zero(t, older[models.ActivityTypeMemberAway], "an app that does not ask never sees the kind")

	var away *models.ActivityEvent
	for _, e := range feedFor(t, w.group.ID.String(), w.tok, "household,member_away") {
		if e.Type == models.ActivityTypeMemberAway {
			away = &e
		}
	}
	require.NotNil(t, away)
	require.NotNil(t, away.TargetUserID)
	require.Equal(t, w.bob.ID, *away.TargetUserID)
	require.NotNil(t, away.Context)
	require.Equal(t, awayDay(1), *away.Context)
	require.NotNil(t, away.DueAt)
	require.Equal(t, awayDay(5), away.DueAt.UTC().Format(time.DateOnly))
}

// household_only keeps the feed to the household's own news: an app reading
// ripples does not page through every list add.
func TestActivity_HouseholdOnly(t *testing.T) {
	w := newChoreTurnsWorld(t)
	ctx := context.Background()
	list := &models.List{GroupID: w.group.ID, Name: "Groceries", Type: "shopping", CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
	require.NoError(t, newTestListRepo().CreateList(ctx, list))
	require.NoError(t, newTestListRepo().CreateItem(ctx, &models.ListItem{ListID: list.ID, Name: "Milk", Quantity: 1, Position: -1, AddedBy: &w.alice.ID}))
	require.NoError(t, newTestGroupRepo().RecordHouseholdChange(ctx, models.HouseholdChange{
		GroupID: w.group.ID, Kind: models.HouseholdChangeHouseholdEdited, ActorID: w.alice.ID, Title: "Flat", Detail: "name,currency",
	}))

	all := typesOf(feedFor(t, w.group.ID.String(), w.tok, "household"))
	require.Positive(t, all[models.ActivityTypeListItemAdded])

	only := typesOf(feedFor(t, w.group.ID.String(), w.tok, "household,household_only,list_item_checked,settlements"))
	require.Zero(t, only[models.ActivityTypeListItemAdded])
	require.Positive(t, only[models.ActivityTypeMemberJoined])
	require.Equal(t, 1, only[models.ActivityTypeHouseholdEdited])
	for typ := range only {
		require.Contains(t, []models.ActivityType{models.ActivityTypeMemberJoined, models.ActivityTypeHouseholdEdited}, typ)
	}
}
