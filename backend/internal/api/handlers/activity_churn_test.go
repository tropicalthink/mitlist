package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// People come and go (D-55): the feed says who left, and someone coming back
// is "rejoined", not a newcomer. An app that does not ask for member_left
// (every app before it) never gets a type it would print raw.
func TestActivity_LeftAndRejoined(t *testing.T) {
	clearTables(t)
	groups, _ := newGroupRouter(t)
	admin := createTestUser(t, "churn-admin@example.com", "Password123!")
	sam := createTestUser(t, "churn-sam@example.com", "Password123!")
	adminTok, samTok := generateTestToken(admin.ID), generateTestToken(sam.ID)

	gid := createGroupViaAPI(t, groups, adminTok, "Hall")
	requireStatus(t, joinViaAPI(t, groups, samTok, mintInviteViaAPI(t, groups, adminTok, gid)), http.StatusOK)
	var firstJoined models.GroupMembership
	require.NoError(t, testDB.QueryRow(t.Context(), "SELECT joined_at FROM group_memberships WHERE group_id = $1 AND user_id = $2", gid, sam.ID).Scan(&firstJoined.JoinedAt))
	requireStatus(t, execRequest(t, groups, "DELETE", "/api/v1/groups/"+gid.String()+"/members/"+sam.ID.String(), nil, samTok), http.StatusNoContent)

	feed := func(include string) []models.ActivityEvent {
		path := "/api/v1/activity?group_id=" + gid.String() + "&limit=50"
		if include != "" {
			path += "&include=" + include
		}
		rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, path, nil, adminTok)
		requireStatus(t, rec, http.StatusOK)
		var body struct {
			Events []models.ActivityEvent `json:"events"`
		}
		parseJSONResponse(t, rec, &body)
		return body.Events
	}
	ofSam := func(events []models.ActivityEvent, typ models.ActivityType) []models.ActivityEvent {
		var out []models.ActivityEvent
		for _, e := range events {
			if e.Type == typ && e.UserID != nil && *e.UserID == sam.ID {
				out = append(out, e)
			}
		}
		return out
	}

	require.Len(t, ofSam(feed("member_left"), models.ActivityTypeMemberLeft), 1, "the feed says Sam left")
	require.Empty(t, ofSam(feed(""), models.ActivityTypeMemberLeft), "an app that did not ask never sees member_left")

	requireStatus(t, joinViaAPI(t, groups, samTok, mintInviteViaAPI(t, groups, adminTok, gid)), http.StatusOK)
	joins := ofSam(feed("member_left"), models.ActivityTypeMemberJoined)
	require.Len(t, joins, 1)
	require.NotNil(t, joins[0].Context)
	require.Equal(t, "rejoined", *joins[0].Context)

	var kept models.GroupMembership
	require.NoError(t, testDB.QueryRow(t.Context(), "SELECT first_joined_at FROM group_memberships WHERE group_id = $1 AND user_id = $2", gid, sam.ID).Scan(&kept.JoinedAt))
	require.WithinDuration(t, firstJoined.JoinedAt, kept.JoinedAt, 0, "the original join date is kept")
}
