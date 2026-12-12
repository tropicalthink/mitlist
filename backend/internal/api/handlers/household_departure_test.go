package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// A temporary member whose last day is over (the member-stays job, D-62)
// leaves the way anyone leaves (D-55): their claim and the dinner they were
// to cook let go, the feed says they left and their section no longer lists
// them. Coming back is "rejoined", with no last day and their kitchen back.
func TestChurn_AStayEndingLeavesLikeAnyoneElse(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai")
	ctx := context.Background()
	ben := h.people["ben"].id

	var list models.List
	parseJSONResponse(t, h.ok("POST", "/lists", map[string]any{"group_id": h.gid, "name": "Shop", "type": "shopping"}, "ana"), &list)
	var item models.ListItem
	parseJSONResponse(t, h.ok("POST", "/lists/"+list.ID.String()+"/items", map[string]any{"name": "Milk", "quantity": 1}, "ana"), &item)
	h.ok("POST", "/lists/"+list.ID.String()+"/items/"+item.ID.String()+"/claim", nil, "ben")

	recipe := uuid.New()
	_, err := testDB.Exec(ctx, "INSERT INTO recipes (id, user_id, title, servings, group_id, visibility, created_at, updated_at) VALUES ($1, $2, 'Dal', 4, $3, 'household', now(), now())", recipe, h.people["ana"].id, h.gid)
	require.NoError(t, err)
	var dinner models.MealPlan
	parseJSONResponse(t, h.ok("POST", "/meal-plans", map[string]any{
		"group_id": h.gid, "date": time.Now().AddDate(0, 0, 3).Format("2006-01-02"), "slot": "dinner", "recipe_id": recipe, "servings": 4, "cook_user_id": ben,
	}, "ana"), &dinner)

	section := uuid.New()
	_, err = testDB.Exec(ctx, "INSERT INTO household_sections (id, group_id, name) VALUES ($1, $2, 'Floor 2')", section, h.gid)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, "INSERT INTO household_section_members (section_id, user_id) VALUES ($1, $2), ($1, $3)", section, ben, h.people["cai"].id)
	require.NoError(t, err)
	sectionMembers := func() []uuid.UUID {
		sections, err := repositories.NewSectionRepository(testDB).ListSections(ctx, h.gid)
		require.NoError(t, err)
		require.Len(t, sections, 1)
		return sections[0].MemberIDs
	}
	ofBen := func(typ models.ActivityType) []models.ActivityEvent {
		var body struct {
			Events []models.ActivityEvent `json:"events"`
		}
		parseJSONResponse(t, h.ok("GET", "/activity?group_id="+h.gid.String()+"&limit=50&include=member_left", nil, "cai"), &body)
		var out []models.ActivityEvent
		for _, e := range body.Events {
			if e.Type == typ && e.UserID != nil && *e.UserID == ben {
				out = append(out, e)
			}
		}
		return out
	}

	_, err = testDB.Exec(ctx, "UPDATE group_memberships SET leaves_on = (now() AT TIME ZONE 'UTC')::date - 2 WHERE group_id = $1 AND user_id = $2", h.gid, ben)
	require.NoError(t, err)
	jobs.NewMemberStays(testDB, nil, logger.New("test")).RunAt(time.Now())

	var gone bool
	require.NoError(t, testDB.QueryRow(ctx, "SELECT left_at IS NOT NULL FROM group_memberships WHERE group_id = $1 AND user_id = $2", h.gid, ben).Scan(&gone))
	require.True(t, gone, "the stay did not end")

	var items []models.ListItem
	parseJSONResponse(t, h.ok("GET", "/lists/"+list.ID.String()+"/items", nil, "cai"), &items)
	require.Len(t, items, 1)
	require.Nil(t, items[0].ClaimedBy, "the claim of someone whose stay ended still holds the item")

	var mp models.MealPlan
	parseJSONResponse(t, h.ok("GET", "/meal-plans/"+dinner.ID.String(), nil, "cai"), &mp)
	require.Nil(t, mp.CookUserID, "a dinner after their stay ended is still theirs to cook")

	require.NotContains(t, sectionMembers(), ben, "their section still lists someone whose stay ended")
	require.Len(t, ofBen(models.ActivityTypeMemberLeft), 1, "the feed does not say ben left")

	h.join("ben")
	joins := ofBen(models.ActivityTypeMemberJoined)
	require.Len(t, joins, 1)
	require.NotNil(t, joins[0].Context)
	require.Equal(t, "rejoined", *joins[0].Context)
	var lastDay *time.Time
	require.NoError(t, testDB.QueryRow(ctx, "SELECT leaves_on FROM group_memberships WHERE group_id = $1 AND user_id = $2", h.gid, ben).Scan(&lastDay))
	require.Nil(t, lastDay, "coming back kept the last day of the stay that ended")
	require.Contains(t, sectionMembers(), ben, "coming back did not bring ben back to his section")
}
