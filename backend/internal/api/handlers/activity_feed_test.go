package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

const allFeedKinds = "member_left,expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created"

type feedPage struct {
	Events     []models.ActivityEvent `json:"events"`
	NextBefore string                 `json:"next_before"`
}

func readFeed(t *testing.T, gid uuid.UUID, token, query string) feedPage {
	t.Helper()
	rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, "/api/v1/activity?group_id="+gid.String()+query, nil, token)
	requireStatus(t, rec, http.StatusOK)
	var page feedPage
	parseJSONResponse(t, rec, &page)
	return page
}

func ofType(events []models.ActivityEvent, typ models.ActivityType) []models.ActivityEvent {
	var out []models.ActivityEvent
	for _, e := range events {
		if e.Type == typ {
			out = append(out, e)
		}
	}
	return out
}

// The feed tells what happened in the household (plans/069): ticks,
// deleted expenses, payments, chore turns changed and notes pinned, each
// with who did it, only to an app that asks; runs merged into one line on
// request; and a deleted expense never vanishes from it.
func TestActivityFeed_ShowsWhatHappened(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	ctx := context.Background()
	groups, _ := newGroupRouter(t)
	lists, _ := newListRouter(t)
	finance, _ := newFinanceRouter(t)
	chores, _ := newChoreRouter(t)
	alex := createTestUser(t, "feed-alex@example.com", "Password123!")
	sam := createTestUser(t, "feed-sam@example.com", "Password123!")
	_, err := testDB.Exec(ctx, "UPDATE users SET first_name = 'Sam', last_name = 'Okafor' WHERE id = $1", sam.ID)
	require.NoError(t, err)
	alexTok, samTok := generateTestToken(alex.ID), generateTestToken(sam.ID)
	gid := createGroupViaAPI(t, groups, alexTok, "Flat")
	requireStatus(t, joinViaAPI(t, groups, samTok, mintInviteViaAPI(t, groups, alexTok, gid)), http.StatusOK)
	_, err = testDB.Exec(ctx, "UPDATE groups SET currency = 'EUR' WHERE id = $1", gid)
	require.NoError(t, err)

	// Another household's news never reaches this feed.
	elsewhere := createGroupViaAPI(t, groups, alexTok, "Elsewhere")
	financeRepo := newTestFinanceRepo()
	newExpense := func(group uuid.UUID, name string, cents int64) uuid.UUID {
		e := &models.Expense{ID: uuid.New(), GroupID: group, PayerID: alex.ID, Amount: cents, Description: name,
			Category: "Food", Currency: "EUR", Date: time.Now().UTC(), CreatedAt: time.Now().UTC(), UpdatedAt: time.Now().UTC()}
		require.NoError(t, financeRepo.CreateExpense(ctx, e))
		return e.ID
	}
	newExpense(elsewhere, "ELSEWHERE rent", 90000)

	// Sam fills the shopping list and ticks two things off.
	listID := uuid.New()
	_, err = testDB.Exec(ctx, "INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')", listID, gid)
	require.NoError(t, err)
	var itemIDs []string
	for _, name := range []string{"Milk", "Eggs", "Bread"} {
		rec := execRequest(t, lists, http.MethodPost, "/api/v1/lists/"+listID.String()+"/items", map[string]any{"name": name}, samTok)
		requireStatus(t, rec, http.StatusCreated)
		var item models.ListItem
		parseJSONResponse(t, rec, &item)
		itemIDs = append(itemIDs, item.ID.String())
	}
	for _, id := range itemIDs[:2] {
		requireStatus(t, execRequest(t, lists, http.MethodPatch, "/api/v1/lists/"+listID.String()+"/items/"+id, map[string]any{"checked": true}, samTok), http.StatusOK)
	}
	// Ticked, then unticked: no longer news.
	requireStatus(t, execRequest(t, lists, http.MethodPatch, "/api/v1/lists/"+listID.String()+"/items/"+itemIDs[2], map[string]any{"checked": true}, samTok), http.StatusOK)
	requireStatus(t, execRequest(t, lists, http.MethodPatch, "/api/v1/lists/"+listID.String()+"/items/"+itemIDs[2], map[string]any{"checked": false}, samTok), http.StatusOK)

	// An expense is added, edited, then deleted by Alex.
	groceries := newExpense(gid, "Groceries", 4200)
	_, err = testDB.Exec(ctx, `INSERT INTO expense_edits (expense_id, group_id, edited_by, changed, amount_before, amount_after, currency_before, currency_after)
		VALUES ($1, $2, $3, '{amount}', 3000, 4200, 'EUR', 'EUR')`, groceries, gid, sam.ID)
	require.NoError(t, err)
	requireStatus(t, execRequest(t, finance, http.MethodDelete, "/api/v1/expenses/"+groceries.String(), nil, alexTok), http.StatusNoContent)

	// Sam pays Alex back and Alex confirms it.
	settlement := uuid.New()
	_, err = testDB.Exec(ctx, `INSERT INTO settlements (id, group_id, from_user_id, to_user_id, amount, status, created_by, responded_at)
		VALUES ($1, $2, $3, $4, 2000, 'confirmed', $3, now())`, settlement, gid, sam.ID, alex.ID)
	require.NoError(t, err)

	// The bins: handed to Sam, moved, then skipped by Sam.
	choreID, due := choreTurnHeldBy(t, chores, alexTok, gid, alex.ID)
	requireStatus(t, execRequest(t, chores, http.MethodPatch, "/api/v1/chores/"+choreID.String()+"/pending",
		map[string]any{"assignee_id": sam.ID}, alexTok), http.StatusNoContent)
	moved := due.Add(48 * time.Hour)
	requireStatus(t, execRequest(t, chores, http.MethodPatch, "/api/v1/chores/"+choreID.String()+"/pending",
		map[string]any{"due_date": moved}, samTok), http.StatusNoContent)
	requireStatus(t, execRequest(t, chores, http.MethodPost, "/api/v1/chores/"+choreID.String()+"/skip",
		map[string]any{}, samTok), http.StatusNoContent)

	// A note on the board.
	_, err = testDB.Exec(ctx, "INSERT INTO pinwall_posts (group_id, user_id, content) VALUES ($1, $2, $3)", gid, sam.ID, "  Bins go out\n tomorrow  ")
	require.NoError(t, err)

	t.Run("an older app gets only the kinds it knows", func(t *testing.T) {
		events := readFeed(t, gid, alexTok, "&limit=100").Events
		for _, e := range events {
			assert.Contains(t, []models.ActivityType{
				models.ActivityTypeListItemAdded, models.ActivityTypeExpenseCreated, models.ActivityTypeExpenseEdited,
				models.ActivityTypeChoreCompleted, models.ActivityTypeMealPlanCreated, models.ActivityTypeRecipeAdded,
				models.ActivityTypeMemberJoined,
			}, e.Type)
			assert.Zero(t, e.Count, "no merged lines for an app that did not ask")
		}
		assert.Len(t, ofType(events, models.ActivityTypeListItemAdded), 3)
		created := ofType(events, models.ActivityTypeExpenseCreated)
		require.Len(t, created, 1, "the deleted expense's line stays; the other household's never shows")
		assert.Equal(t, "Groceries", created[0].Title)
		assert.Equal(t, groceries.String(), created[0].EntityId)
		edited := ofType(events, models.ActivityTypeExpenseEdited)
		require.Len(t, edited, 1, "an edit outlives the expense")
		assert.Equal(t, "Groceries", edited[0].Title)
	})

	t.Run("an app that asks gets every kind, with who and what", func(t *testing.T) {
		events := readFeed(t, gid, alexTok, "&limit=100&include="+allFeedKinds).Events

		checked := ofType(events, models.ActivityTypeListItemChecked)
		require.Len(t, checked, 2, "an unticked item is no longer news")
		for _, e := range checked {
			require.NotNil(t, e.UserID)
			assert.Equal(t, sam.ID, *e.UserID)
			require.NotNil(t, e.Context)
			assert.Equal(t, "Groceries", *e.Context)
			assert.Equal(t, listID.String(), e.EntityId)
		}

		deleted := ofType(events, models.ActivityTypeExpenseDeleted)
		require.Len(t, deleted, 1)
		assert.Equal(t, "Groceries", deleted[0].Title)
		require.NotNil(t, deleted[0].UserID)
		assert.Equal(t, alex.ID, *deleted[0].UserID, "who deleted it")
		require.NotNil(t, deleted[0].Amount)
		assert.EqualValues(t, 4200, *deleted[0].Amount)
		assert.Equal(t, "EUR", deleted[0].Currency)

		sent := ofType(events, models.ActivityTypeSettlementSent)
		require.Len(t, sent, 1)
		assert.Equal(t, sam.ID, *sent[0].UserID)
		require.NotNil(t, sent[0].TargetUserID)
		assert.Equal(t, alex.ID, *sent[0].TargetUserID)
		assert.EqualValues(t, 2000, *sent[0].Amount)
		assert.Equal(t, "EUR", sent[0].Currency)
		confirmed := ofType(events, models.ActivityTypeSettlementConfirmed)
		require.Len(t, confirmed, 1)
		assert.Equal(t, alex.ID, *confirmed[0].UserID, "the one who did not record it answers")
		assert.Equal(t, sam.ID, *confirmed[0].TargetUserID)
		require.NotNil(t, confirmed[0].TargetUserName)
		assert.Equal(t, "Sam Okafor", *confirmed[0].TargetUserName)
		require.NotNil(t, confirmed[0].Context)
		assert.Equal(t, "from", *confirmed[0].Context, "Sam paid Alex")

		var handed *models.ActivityEvent
		for _, e := range ofType(events, models.ActivityTypeChoreHandedOn) {
			if e.TargetUserID != nil && *e.TargetUserID == sam.ID {
				handed = &e
			}
		}
		require.NotNil(t, handed, "the turn handed to Sam")
		assert.Equal(t, alex.ID, *handed.UserID)
		assert.Equal(t, "Take out the bins", handed.Title)
		var rescheduled *models.ActivityEvent
		for _, e := range ofType(events, models.ActivityTypeChoreRescheduled) {
			if *e.UserID == sam.ID {
				rescheduled = &e
			}
		}
		require.NotNil(t, rescheduled)
		require.NotNil(t, rescheduled.DueAt)
		assert.WithinDuration(t, moved, *rescheduled.DueAt, time.Second)
		skipped := ofType(events, models.ActivityTypeChoreSkipped)
		require.Len(t, skipped, 1)
		assert.Equal(t, sam.ID, *skipped[0].UserID)

		notes := ofType(events, models.ActivityTypePinwallPost)
		require.Len(t, notes, 1)
		assert.Equal(t, "Bins go out tomorrow", notes[0].Title)

		for _, e := range events {
			assert.Equal(t, gid, e.GroupID)
		}
	})

	t.Run("runs read as one line when asked", func(t *testing.T) {
		events := readFeed(t, gid, alexTok, "&limit=100&include=grouped,"+allFeedKinds).Events
		added := ofType(events, models.ActivityTypeListItemAdded)
		require.Len(t, added, 1)
		assert.Equal(t, 3, added[0].Count, "Sam added 3 things to Groceries")
		checked := ofType(events, models.ActivityTypeListItemChecked)
		require.Len(t, checked, 1)
		assert.Equal(t, 2, checked[0].Count)
	})

	t.Run("pages follow on without gaps or repeats", func(t *testing.T) {
		for _, include := range []string{allFeedKinds, "grouped," + allFeedKinds} {
			all := readFeed(t, gid, alexTok, "&limit=100&include="+include).Events
			var paged []models.ActivityEvent
			before := ""
			for range 50 {
				page := readFeed(t, gid, alexTok, "&limit=2&include="+include+before)
				paged = append(paged, page.Events...)
				if page.NextBefore == "" {
					break
				}
				before = "&before=" + page.NextBefore
			}
			ids := func(events []models.ActivityEvent) []string {
				var out []string
				for _, e := range events {
					out = append(out, fmt.Sprintf("%s/%s/%d", e.Type, e.ID, e.Count))
				}
				return out
			}
			assert.Equal(t, ids(all), ids(paged), include)
		}
	})

	t.Run("a bad cursor is a bad request", func(t *testing.T) {
		rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, "/api/v1/activity?group_id="+gid.String()+"&before=nope", nil, alexTok)
		requireStatus(t, rec, http.StatusBadRequest)
	})

	t.Run("Home sends the new kinds only to an app that asks", func(t *testing.T) {
		groupRepo, recipeRepo := newTestGroupRepo(), newTestRecipeRepo()
		home := NewHomeHandler(services.NewHomeService(
			services.NewGroupService(groupRepo, newTestUserRepo()),
			services.NewActivityService(repositories.NewActivityRepository(testDB), groupRepo),
			services.NewPinwallService(repositories.NewPinwallRepository(testDB), groupRepo),
			services.NewMealPlanService(repositories.NewMealPlanRepo(testDB), groupRepo, recipeRepo, newTestListRepo()),
			services.NewRecipeService(recipeRepo, groupRepo, newTestUserRepo()),
		))
		router := chi.NewRouter()
		router.Use(testAuthMiddleware)
		home.RegisterRoutes(router)
		snapshot := func(query string) models.HomeSnapshot {
			rec := execRequest(t, router, http.MethodGet, fmt.Sprintf("/groups/%s/home?date=%s%s", gid, time.Now().Format("2006-01-02"), query), nil, alexTok)
			requireStatus(t, rec, http.StatusOK)
			var s models.HomeSnapshot
			parseJSONResponse(t, rec, &s)
			return s
		}
		for _, e := range snapshot("").Activities {
			assert.NotEqual(t, models.ActivityTypePinwallPost, e.Type)
			assert.Zero(t, e.Count)
		}
		newer := snapshot("&include=entries,grouped," + allFeedKinds).Activities
		require.NotEmpty(t, newer)
		assert.Equal(t, models.ActivityTypePinwallPost, newer[0].Type, "the newest news first")
	})
}
