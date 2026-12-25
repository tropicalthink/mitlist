package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// A household without an admin (D-82, plans/070): who moved in first decides.

// seniorityWorld is a household where alice moved in first, then bob, then
// carol, a month, three weeks and ten days ago.
type seniorityWorld struct {
	group                 *models.Group
	alice, bob, carol     *models.User
	groups, money         chi.Router
	chores, sections      chi.Router
	activity              chi.Router
	stranger              *models.User
	movedIn               map[uuid.UUID]time.Time
	aliceTok, bobTok      string
	carolTok, strangerTok string
}

func newSeniorityWorld(t *testing.T) seniorityWorld {
	t.Helper()
	clearTables(t)
	w := seniorityWorld{
		alice:    createTestUser(t, "alice-sen@example.com", "Password123!"),
		bob:      createTestUser(t, "bob-sen@example.com", "Password123!"),
		carol:    createTestUser(t, "carol-sen@example.com", "Password123!"),
		stranger: createTestUser(t, "stranger-sen@example.com", "Password123!"),
		movedIn:  map[uuid.UUID]time.Time{},
	}
	w.group = &models.Group{Name: "Home", Currency: "EUR", CreatedBy: w.alice.ID}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), w.group))
	for i, u := range []*models.User{w.alice, w.bob, w.carol} {
		at := time.Now().UTC().Add(-time.Duration(30-10*i) * 24 * time.Hour).Truncate(time.Microsecond)
		w.movedIn[u.ID] = at
		execSQL(t, `INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES ($1, $2, $3, 'member', $4)`,
			uuid.New(), w.group.ID, u.ID, at)
	}
	w.aliceTok, w.bobTok, w.carolTok = generateTestToken(w.alice.ID), generateTestToken(w.bob.ID), generateTestToken(w.carol.ID)
	w.strangerTok = generateTestToken(w.stranger.ID)
	w.groups = newStayRouter(t)
	w.money, _ = newFinanceRouter(t)
	w.chores, _ = newChoreRouter(t)
	sections := services.NewSectionService(repositories.NewSectionRepository(testDB), newTestGroupRepo(), sse.New())
	w.sections = chi.NewRouter()
	w.sections.Use(testAuthMiddleware)
	w.sections.Route("/api/v1", NewSectionHandler(sections).RegisterRoutes)
	w.activity = chi.NewRouter()
	w.activity.Use(testAuthMiddleware)
	w.activity.Route("/api/v1", NewActivityHandler(services.NewActivityService(newTestActivityRepo(), newTestGroupRepo())).RegisterRoutes)
	return w
}

func (w seniorityWorld) member(path string) string {
	return "/api/v1/groups/" + w.group.ID.String() + "/members/" + path
}

// remove is DELETE /groups/{id}/members/{user_id} by by.
func (w seniorityWorld) remove(t *testing.T, by string, who *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.groups, http.MethodDelete, w.member(who.ID.String()), nil, by)
}

func (w seniorityWorld) movedOut(t *testing.T, by string, who *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.groups, http.MethodPost, w.member(who.ID.String()+"/moved-out"), nil, by)
}

func (w seniorityWorld) stillHere(t *testing.T, by string, who *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.groups, http.MethodDelete, w.member(who.ID.String()+"/moved-out"), nil, by)
}

func (w seniorityWorld) restore(t *testing.T, by string, who *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.groups, http.MethodPost, w.member(who.ID.String()+"/restore"), nil, by)
}

// httpResult is an answer's status and, for an error, its reason.
type httpResult struct {
	code   int
	reason string
	body   []byte
}

func (w seniorityWorld) call(t *testing.T, router http.Handler, method, path string, body any, token string) *httpResult {
	t.Helper()
	rec := execRequest(t, router, method, path, body, token)
	out := &httpResult{code: rec.Code, body: rec.Body.Bytes()}
	if rec.Code >= 400 && strings.HasPrefix(rec.Body.String(), "{") {
		if reason, ok := parseErrorResponse(t, rec)["reason"].(string); ok {
			out.reason = reason
		}
	}
	return out
}

func (w seniorityWorld) lives(t *testing.T, user *models.User) bool {
	t.Helper()
	var n int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT count(*) FROM group_memberships WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL`, w.group.ID, user.ID).Scan(&n))
	return n == 1
}

// roster is the member list as reader reads it, by user.
func (w seniorityWorld) roster(t *testing.T, token string, query string) map[uuid.UUID]models.GroupMemberProfile {
	t.Helper()
	rec := execRequest(t, w.groups, http.MethodGet, "/api/v1/groups/"+w.group.ID.String()+"/members"+query, nil, token)
	requireStatus(t, rec, http.StatusOK)
	var members []models.GroupMemberProfile
	parseJSONResponse(t, rec, &members)
	out := map[uuid.UUID]models.GroupMemberProfile{}
	for _, m := range members {
		out[m.UserID] = m
	}
	return out
}

// feed is the household's feed lines of D-82's kinds, oldest first, as
// "kind actor target".
func (w seniorityWorld) feed(t *testing.T) []string {
	t.Helper()
	rec := execRequest(t, w.activity, http.MethodGet,
		"/api/v1/activity?group_id="+w.group.ID.String()+"&include=household,member_left&limit=50", nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var page struct {
		Events []models.ActivityEvent `json:"events"`
	}
	parseJSONResponse(t, rec, &page)
	names := map[uuid.UUID]string{w.alice.ID: "alice", w.bob.ID: "bob", w.carol.ID: "carol"}
	var out []string
	for i := len(page.Events) - 1; i >= 0; i-- {
		e := page.Events[i]
		line := string(e.Type)
		if e.UserID != nil {
			line += " " + names[*e.UserID]
		}
		if e.TargetUserID != nil {
			line += " " + names[*e.TargetUserID]
		}
		switch e.Type {
		case models.ActivityTypeMemberRemoved, models.ActivityTypeMemberRestored, models.ActivityTypeMovedOutAsked,
			models.ActivityTypeStillLivesHere, models.ActivityTypeMovedOutWithdrawn, models.ActivityTypeHouseholdEdited,
			models.ActivityTypeSectionEdited, models.ActivityTypeMemberLeft:
			out = append(out, line)
		}
	}
	return out
}

func (w seniorityWorld) setGuest(t *testing.T, user *models.User, lastSeen time.Duration) {
	t.Helper()
	execSQL(t, `UPDATE users SET is_guest = true, guest_last_seen_at = now() - $2::interval WHERE id = $1`,
		user.ID, lastSeen.String())
}

// --- The table "What admin guards today", one test per row -----------------

// Remove another member: someone who moved in after you, at once; someone
// before you, refused with moved_in_before_you. A stranger let in by a
// leaked link is the newest and can remove nobody.
func TestSeniority_RemoveAnotherMember(t *testing.T) {
	w := newSeniorityWorld(t)
	assert.Equal(t, &httpResult{code: 403, reason: "moved_in_before_you"}, strip(w.remove(t, w.carolTok, w.bob)))
	assert.Equal(t, &httpResult{code: 403, reason: "moved_in_before_you"}, strip(w.remove(t, w.bobTok, w.alice)))
	assert.Equal(t, 403, w.remove(t, w.strangerTok, w.carol).code, "not a member")
	assert.Equal(t, 204, w.remove(t, w.bobTok, w.carol).code)
	assert.False(t, w.lives(t, w.carol))
	assert.Equal(t, []string{"member_removed bob carol"}, w.feed(t), "a removal is one line, not also a leave")

	former := w.roster(t, w.aliceTok, "?include_former=true")[w.carol.ID]
	require.NotNil(t, former.RemovedBy)
	assert.Equal(t, w.bob.ID, *former.RemovedBy)
	assert.True(t, former.CanRestore, "alice moved in before carol")
}

// Set another member's last day: for someone after you you set it; someone
// before you you can only say moved out.
func TestSeniority_SetAnotherMembersLastDay(t *testing.T) {
	w := newSeniorityWorld(t)
	stay := func(tok string, who *models.User) int {
		return w.call(t, w.groups, http.MethodPut, w.member(who.ID.String()+"/stay"), map[string]any{"leaves_on": awayDay(20)}, tok).code
	}
	assert.Equal(t, 403, stay(w.carolTok, w.alice))
	assert.Equal(t, 200, stay(w.aliceTok, w.carol))
	assert.Equal(t, 200, stay(w.bobTok, w.bob))
}

// Rename, description, currency: any member, with a feed line.
func TestSeniority_EditTheHousehold(t *testing.T) {
	w := newSeniorityWorld(t)
	rec := w.call(t, w.groups, http.MethodPatch, "/api/v1/groups/"+w.group.ID.String(), map[string]any{"name": "Maple House"}, w.carolTok)
	require.Equal(t, 200, rec.code, string(rec.body))
	assert.Equal(t, 403, w.call(t, w.groups, http.MethodPatch, "/api/v1/groups/"+w.group.ID.String(), map[string]any{"name": "Mine"}, w.strangerTok).code)
	assert.Equal(t, []string{"household_edited carol"}, w.feed(t))
}

// Delete the household: only its last member; while others live there it is
// theirs too.
func TestSeniority_DeleteTheHousehold(t *testing.T) {
	w := newSeniorityWorld(t)
	gid := "/api/v1/groups/" + w.group.ID.String()
	assert.Equal(t, &httpResult{code: 403, reason: "others_live_here"}, strip(w.call(t, w.groups, http.MethodDelete, gid, nil, w.aliceTok)))
	require.Equal(t, 204, w.remove(t, w.aliceTok, w.carol).code)
	require.Equal(t, 204, w.remove(t, w.aliceTok, w.bob).code)
	assert.Equal(t, 204, w.call(t, w.groups, http.MethodDelete, gid, nil, w.aliceTok).code)
}

// Change a role: gone.
func TestSeniority_ChangeARoleIsGone(t *testing.T) {
	w := newSeniorityWorld(t)
	assert.Equal(t, 410, w.call(t, w.groups, http.MethodPatch, w.member(w.bob.ID.String()), map[string]any{"role": "admin"}, w.aliceTok).code)
}

// Pending claims: nothing made them any more, and the routes are gone.
func TestSeniority_PendingClaimRoutesAreGone(t *testing.T) {
	w := newSeniorityWorld(t)
	assert.Equal(t, 404, w.call(t, w.groups, http.MethodGet, "/api/v1/groups/"+w.group.ID.String()+"/pending-claims", nil, w.aliceTok).code)
}

func (w seniorityWorld) expense(t *testing.T, token string, payer *models.User, split ...*models.User) models.Expense {
	t.Helper()
	ids := make([]uuid.UUID, 0, len(split))
	for _, u := range split {
		ids = append(ids, u.ID)
	}
	rec := execRequest(t, w.money, http.MethodPost, "/api/v1/expenses", map[string]any{
		"group_id": w.group.ID, "payer_id": payer.ID, "amount": 3000, "currency": "EUR", "description": "Shop",
		"split_user_ids": ids,
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var e models.Expense
	parseJSONResponse(t, rec, &e)
	return e
}

// Name another member as payer: any member.
func TestSeniority_NameAnotherMemberAsPayer(t *testing.T) {
	w := newSeniorityWorld(t)
	e := w.expense(t, w.carolTok, w.alice, w.alice, w.bob)
	assert.Equal(t, w.alice.ID, e.PayerID)
	rec := w.call(t, w.money, http.MethodPatch, "/api/v1/expenses/"+e.ID.String(), map[string]any{"payer_id": w.bob.ID}, w.carolTok)
	assert.Equal(t, 200, rec.code, string(rec.body))
}

// Delete an expense: anyone whose money is in it, and whoever added it.
func TestSeniority_DeleteAnExpense(t *testing.T) {
	w := newSeniorityWorld(t)
	del := func(e models.Expense, tok string) int {
		return w.call(t, w.money, http.MethodDelete, "/api/v1/expenses/"+e.ID.String(), nil, tok).code
	}
	mine := w.expense(t, w.carolTok, w.alice, w.alice, w.bob)
	theirs := w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)
	shared := w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)

	assert.Equal(t, 403, del(theirs, w.carolTok), "carol's money is not in it")
	assert.Equal(t, 204, del(mine, w.carolTok), "carol added it")
	assert.Equal(t, 204, del(shared, w.bobTok), "bob shares it")
	assert.Equal(t, 204, del(theirs, w.aliceTok), "alice paid it")
}

// The expense list says who added an expense someone else paid, so the app
// can offer them Delete; an expense its payer added names nobody.
func TestSeniority_TheExpenseListSaysWhoAddedIt(t *testing.T) {
	w := newSeniorityWorld(t)
	forAlice := w.expense(t, w.carolTok, w.alice, w.alice, w.bob)
	own := w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)
	rec := execRequest(t, w.money, http.MethodGet, "/api/v1/expenses?group_id="+w.group.ID.String(), nil, w.carolTok)
	requireStatus(t, rec, http.StatusOK)
	var listed []map[string]any
	parseJSONResponse(t, rec, &listed)
	byID := map[string]map[string]any{}
	for _, e := range listed {
		byID[e["id"].(string)] = e
	}
	require.Contains(t, byID, forAlice.ID.String())
	assert.Equal(t, w.carol.ID.String(), byID[forAlice.ID.String()]["created_by"])
	require.Contains(t, byID, own.ID.String())
	assert.NotContains(t, byID[own.ID.String()], "created_by")
}

// Change the split of someone else's expense: anyone whose money is in it.
func TestSeniority_ChangeTheSplitOfSomeoneElsesExpense(t *testing.T) {
	w := newSeniorityWorld(t)
	e := w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)
	path := "/api/v1/expenses/" + e.ID.String() + "/splits"
	var splits []models.Split
	rec := execRequest(t, w.money, http.MethodGet, path, nil, w.aliceTok)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &splits)
	require.Len(t, splits, 2)
	assert.Equal(t, 403, w.call(t, w.money, http.MethodDelete, path+"/"+splits[0].ID.String(), nil, w.carolTok).code)
	assert.NotEqual(t, 403, w.call(t, w.money, http.MethodDelete, path+"/"+splits[0].ID.String(), nil, w.bobTok).code, "bob is in it")
}

func (w seniorityWorld) settle(t *testing.T, token string, from, to *models.User) (int, models.Settlement) {
	t.Helper()
	return recordSettlement(t, w.money, w.group.ID, from.ID, to.ID, 1000, token)
}

// Delete someone else's payment: only its two sides.
func TestSeniority_DeleteSomeoneElsesPayment(t *testing.T) {
	w := newSeniorityWorld(t)
	code, s := w.settle(t, w.bobTok, w.bob, w.carol)
	require.Equal(t, 201, code)
	assert.Equal(t, 403, w.call(t, w.money, http.MethodDelete, "/api/v1/finance/settlements/"+s.ID.String(), nil, w.aliceTok).code,
		"alice moved in first, but it is not her payment")
	assert.Equal(t, 204, w.call(t, w.money, http.MethodDelete, "/api/v1/finance/settlements/"+s.ID.String(), nil, w.carolTok).code)
}

// Confirm a payment to someone who left: they themselves, else the
// longest-standing member (never the payer themselves).
func TestSeniority_ConfirmAPaymentToSomeoneWhoLeft(t *testing.T) {
	w := newSeniorityWorld(t)
	w.expense(t, w.carolTok, w.carol, w.bob, w.carol)
	require.Equal(t, 204, w.remove(t, w.aliceTok, w.carol).code)

	code, s := w.settle(t, w.bobTok, w.bob, w.carol)
	require.Equal(t, 201, code)
	confirm := func(tok string) int {
		return w.call(t, w.money, http.MethodPost, "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, tok).code
	}
	assert.Equal(t, 403, confirm(w.bobTok), "the payer cannot confirm their own payment")
	assert.Equal(t, 200, confirm(w.aliceTok), "alice is the longest-standing member")

	code, s = w.settle(t, w.bobTok, w.bob, w.carol)
	require.Equal(t, 201, code)
	assert.Equal(t, 200, confirm(w.carolTok), "carol answers for her own money")
}

// Delete a repeating expense: anyone in it.
func TestSeniority_DeleteARepeatingExpense(t *testing.T) {
	w := newSeniorityWorld(t)
	rec := execRequest(t, w.money, http.MethodPost, "/api/v1/recurring-expenses", map[string]any{
		"group_id": w.group.ID, "payer_id": w.alice.ID, "amount": 5000, "currency": "EUR", "description": "Internet",
		"frequency": "monthly", "next_due": time.Now().UTC().Add(72 * time.Hour).Format(time.RFC3339),
		"split_mode": "equal", "split_inputs": []map[string]any{{"user_id": w.alice.ID}, {"user_id": w.bob.ID}},
	}, w.aliceTok)
	requireStatus(t, rec, http.StatusCreated)
	var re models.RecurringExpense
	parseJSONResponse(t, rec, &re)
	path := "/api/v1/recurring-expenses/" + re.ID.String()
	assert.Equal(t, 403, w.call(t, w.money, http.MethodDelete, path, nil, w.carolTok).code)
	assert.Equal(t, 204, w.call(t, w.money, http.MethodDelete, path, nil, w.bobTok).code)
}

// Rotate a chore by hand: any member.
func TestSeniority_RotateAChore(t *testing.T) {
	w := newSeniorityWorld(t)
	rec := execRequest(t, w.chores, http.MethodPost, "/api/v1/chores", map[string]any{
		"group_id": w.group.ID, "name": "Bins", "frequency": "weekly", "assignment_type": "round-robin",
	}, w.aliceTok)
	requireStatus(t, rec, http.StatusCreated)
	var chore models.Chore
	parseJSONResponse(t, rec, &chore)
	// The turn is still open, so the rotate is refused as a validation, not
	// as a permission: carol may.
	res := w.call(t, w.chores, http.MethodPost, "/api/v1/chores/"+chore.ID.String()+"/rotate", map[string]any{}, w.carolTok)
	assert.NotEqual(t, 403, res.code, string(res.body))
	assert.Equal(t, 403, w.call(t, w.chores, http.MethodPost, "/api/v1/chores/"+chore.ID.String()+"/rotate", map[string]any{}, w.strangerTok).code)
}

// Sections: any member makes, renames, deletes and fills them, with feed
// lines.
func TestSeniority_Sections(t *testing.T) {
	w := newSeniorityWorld(t)
	base := "/api/v1/groups/" + w.group.ID.String() + "/sections"
	rec := w.call(t, w.sections, http.MethodPost, base, map[string]any{"name": "Kitchen 1"}, w.carolTok)
	require.Equal(t, 201, rec.code, string(rec.body))
	var k sectionView
	require.NoError(t, json.Unmarshal(rec.body, &k))
	assert.Equal(t, 204, w.call(t, w.sections, http.MethodPut, base+"/"+k.ID.String()+"/members",
		map[string]any{"user_ids": []uuid.UUID{w.alice.ID, w.bob.ID}}, w.carolTok).code)
	assert.Equal(t, 403, w.call(t, w.sections, http.MethodPost, base, map[string]any{"name": "Mine"}, w.strangerTok).code)
	assert.Equal(t, []string{"section_edited carol", "section_edited carol"}, w.feed(t))
}

// --- Seniority's edge cases ------------------------------------------------

// Two who moved in at the same moment: the lower user id counts as first.
func TestSeniority_TieGoesByUserID(t *testing.T) {
	w := newSeniorityWorld(t)
	execSQL(t, `UPDATE group_memberships SET joined_at = $3 WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.carol.ID, w.movedIn[w.bob.ID])
	first, second := w.bob, w.carol
	if w.carol.ID.String() < w.bob.ID.String() {
		first, second = w.carol, w.bob
	}
	assert.Equal(t, 403, w.remove(t, generateTestToken(second.ID), first).code)
	assert.Equal(t, 204, w.remove(t, generateTestToken(first.ID), second).code)
}

// Someone who moves back keeps their place: the day they first moved in.
func TestSeniority_RejoinKeepsThePlace(t *testing.T) {
	w := newSeniorityWorld(t)
	require.Equal(t, 204, w.call(t, w.groups, http.MethodDelete, w.member(w.bob.ID.String()), nil, w.bobTok).code, "bob leaves")
	require.NoError(t, newTestGroupRepo().CreateMembership(context.Background(),
		&models.GroupMembership{GroupID: w.group.ID, UserID: w.bob.ID, Role: "member", JoinedAt: time.Now().UTC()}))

	assert.Equal(t, 403, w.remove(t, w.carolTok, w.bob).code, "bob still moved in before carol")
	got := w.roster(t, w.carolTok, "")[w.bob.ID]
	assert.WithinDuration(t, w.movedIn[w.bob.ID], got.FirstJoinedAt, time.Millisecond)
	assert.Equal(t, 204, w.remove(t, w.bobTok, w.carol).code)
}

// A temporary member (a last day of their own) still counts by move-in day.
func TestSeniority_TemporaryMemberKeepsThePlace(t *testing.T) {
	w := newSeniorityWorld(t)
	require.Equal(t, 200, w.call(t, w.groups, http.MethodPut, w.member(w.bob.ID.String()+"/stay"), map[string]any{"leaves_on": awayDay(30)}, w.bobTok).code)
	assert.Equal(t, 403, w.remove(t, w.carolTok, w.bob).code)
	assert.Equal(t, 204, w.remove(t, w.bobTok, w.carol).code)
	assert.Equal(t, &httpResult{code: 409, reason: "already_leaving"}, strip(w.movedOut(t, w.aliceTok, w.bob)), "bob already set his last day")
}

// A guest nobody has seen for a week anyone may remove, whenever they moved
// in; a guest seen six days ago only those who moved in before them.
func TestSeniority_GuestSeenSixVersusEightDaysAgo(t *testing.T) {
	w := newSeniorityWorld(t)
	w.setGuest(t, w.alice, 6*24*time.Hour)
	assert.Equal(t, 403, w.remove(t, w.carolTok, w.alice).code)
	assert.False(t, w.roster(t, w.carolTok, "")[w.alice.ID].CanRemove)
	assert.True(t, w.roster(t, w.carolTok, "")[w.alice.ID].CanAskMovedOut)

	w.setGuest(t, w.alice, 8*24*time.Hour)
	got := w.roster(t, w.carolTok, "")[w.alice.ID]
	assert.True(t, got.CanRemove)
	assert.False(t, got.CanAskMovedOut)
	require.NotNil(t, got.LastSeenAt)
	assert.Nil(t, w.roster(t, w.carolTok, "")[w.bob.ID].LastSeenAt, "only a guest's last visit is sent")
	assert.Equal(t, 204, w.remove(t, w.carolTok, w.alice).code)
}

// The member list: who moved in first is sent as role admin for older apps,
// and per member what the reader may do.
func TestSeniority_MemberList(t *testing.T) {
	w := newSeniorityWorld(t)
	byAlice := w.roster(t, w.aliceTok, "")
	assert.Equal(t, "admin", byAlice[w.alice.ID].Role)
	assert.Equal(t, "member", byAlice[w.bob.ID].Role)
	assert.Equal(t, [3]bool{false, true, true}, [3]bool{byAlice[w.alice.ID].CanRemove, byAlice[w.bob.ID].CanRemove, byAlice[w.carol.ID].CanRemove})
	assert.WithinDuration(t, w.movedIn[w.carol.ID], byAlice[w.carol.ID].FirstJoinedAt, time.Millisecond)

	byCarol := w.roster(t, w.carolTok, "")
	assert.Equal(t, [2]bool{false, false}, [2]bool{byCarol[w.alice.ID].CanRemove, byCarol[w.bob.ID].CanRemove})
	assert.Equal(t, [3]bool{true, true, false}, [3]bool{byCarol[w.alice.ID].CanAskMovedOut, byCarol[w.bob.ID].CanAskMovedOut, byCarol[w.carol.ID].CanAskMovedOut})

	// When alice leaves, bob is sent as admin: an older app keeps someone
	// who can act.
	require.Equal(t, 204, w.call(t, w.groups, http.MethodDelete, w.member(w.alice.ID.String()), nil, w.aliceTok).code)
	assert.Equal(t, "admin", w.roster(t, w.carolTok, "")[w.bob.ID].Role)
}

// --- "Moved out" ---------------------------------------------------------

// Carol says alice moved out: alice's last day is a week ahead, she is told,
// and the member-stays job ends her membership once the day is over.
func TestMovedOut_EndsThroughTheMemberStaysJob(t *testing.T) {
	w := newSeniorityWorld(t)
	rec := w.movedOut(t, w.carolTok, w.alice)
	require.Equal(t, 200, rec.code, string(rec.body))
	var answer struct {
		UserID   uuid.UUID `json:"user_id"`
		LeavesOn string    `json:"leaves_on"`
	}
	require.NoError(t, json.Unmarshal(rec.body, &answer))
	want := time.Now().UTC().AddDate(0, 0, 7).Format(time.DateOnly)
	assert.Equal(t, want, answer.LeavesOn)

	got := w.roster(t, w.bobTok, "")[w.alice.ID]
	require.NotNil(t, got.LeavesOn)
	assert.Equal(t, want, *got.LeavesOn)
	require.NotNil(t, got.LeaveRequestedBy)
	assert.Equal(t, w.carol.ID, *got.LeaveRequestedBy)
	assert.False(t, got.CanAskMovedOut, "already asked")
	assert.Equal(t, &httpResult{code: 409, reason: "already_asked"}, strip(w.movedOut(t, w.bobTok, w.alice)))

	day, err := time.Parse(time.DateOnly, want)
	require.NoError(t, err)
	jobs.NewMemberStays(testDB, nil, logger.New("test")).RunAt(day.Add(24 * time.Hour).Add(-time.Hour))
	assert.True(t, w.lives(t, w.alice), "her last day is not over yet")
	jobs.NewMemberStays(testDB, nil, logger.New("test")).RunAt(day.Add(25 * time.Hour))
	assert.False(t, w.lives(t, w.alice))
	assert.Equal(t, []string{"moved_out_asked carol alice", "member_left alice"}, w.feed(t))
}

// "I still live here" cancels it; then nobody may ask again for 30 days.
func TestMovedOut_StillLiveHereAndTheThirtyDayQuiet(t *testing.T) {
	w := newSeniorityWorld(t)
	require.Equal(t, 200, w.movedOut(t, w.carolTok, w.alice).code)
	assert.Equal(t, 403, w.stillHere(t, w.bobTok, w.alice).code, "only alice, or carol who asked, takes it back")
	assert.Equal(t, 204, w.stillHere(t, w.aliceTok, w.alice).code)
	got := w.roster(t, w.bobTok, "")[w.alice.ID]
	assert.Nil(t, got.LeavesOn)
	require.NotNil(t, got.AskQuietUntil)
	assert.False(t, got.CanAskMovedOut)

	assert.Equal(t, &httpResult{code: 409, reason: "asked_recently"}, strip(w.movedOut(t, w.bobTok, w.alice)))
	assert.Equal(t, &httpResult{code: 409, reason: "not_asked"}, strip(w.stillHere(t, w.aliceTok, w.alice)))

	execSQL(t, `UPDATE group_memberships SET leave_contested_at = now() - INTERVAL '29 days' WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.alice.ID)
	assert.Equal(t, 409, w.movedOut(t, w.bobTok, w.alice).code)
	execSQL(t, `UPDATE group_memberships SET leave_contested_at = now() - INTERVAL '31 days' WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.alice.ID)
	assert.Equal(t, 200, w.movedOut(t, w.bobTok, w.alice).code)

	// The one who asked may take it back, which starts no new quiet.
	assert.Equal(t, 204, w.stillHere(t, w.bobTok, w.alice).code)
	assert.Equal(t, 200, w.movedOut(t, w.carolTok, w.alice).code)
	assert.Equal(t, []string{
		"moved_out_asked carol alice", "still_lives_here alice alice",
		"moved_out_asked bob alice", "moved_out_withdrawn bob alice",
		"moved_out_asked carol alice",
	}, w.feed(t))

	// Answering through DELETE .../stay, as an older app would, is the same.
	assert.Equal(t, 200, w.call(t, w.groups, http.MethodDelete, w.member(w.alice.ID.String()+"/stay"), nil, w.aliceTok).code)
	assert.NotNil(t, w.roster(t, w.bobTok, "")[w.alice.ID].AskQuietUntil)
}

// Asking about yourself is leaving; a stranger asks about nobody.
func TestMovedOut_Refusals(t *testing.T) {
	w := newSeniorityWorld(t)
	assert.Equal(t, 400, w.movedOut(t, w.aliceTok, w.alice).code)
	assert.Equal(t, 403, w.movedOut(t, w.strangerTok, w.alice).code)
	assert.Equal(t, 404, w.movedOut(t, w.aliceTok, w.stranger).code)
}

// --- Undo ------------------------------------------------------------------

// A removal is undone within 24 hours by who removed them or anyone who
// moved in before them, and the person keeps the day they first moved in.
func TestRemoval_UndoRestoresTheMoveInDay(t *testing.T) {
	w := newSeniorityWorld(t)
	require.Equal(t, 204, w.remove(t, w.bobTok, w.carol).code)
	assert.Equal(t, 403, w.restore(t, w.carolTok, w.carol).code, "carol lives there no more")
	assert.Equal(t, 204, w.restore(t, w.aliceTok, w.carol).code)
	assert.True(t, w.lives(t, w.carol))
	got := w.roster(t, w.aliceTok, "")[w.carol.ID]
	assert.WithinDuration(t, w.movedIn[w.carol.ID], got.FirstJoinedAt, time.Millisecond)
	assert.Equal(t, &httpResult{code: 409, reason: "not_removed"}, strip(w.restore(t, w.aliceTok, w.carol)), "she lives here")

	require.Equal(t, 204, w.remove(t, w.bobTok, w.carol).code)
	execSQL(t, `UPDATE group_memberships SET left_at = now() - INTERVAL '25 hours' WHERE group_id = $1 AND user_id = $2 AND left_at IS NOT NULL`, w.group.ID, w.carol.ID)
	assert.Equal(t, &httpResult{code: 409, reason: "undo_expired"}, strip(w.restore(t, w.bobTok, w.carol)))
	assert.Equal(t, []string{"member_removed bob carol", "member_restored alice carol", "member_removed bob carol"}, w.feed(t))
}

// Someone who left of their own accord comes back with an invite, not Undo;
// and only who removed them, or someone who moved in before them, undoes it.
func TestRemoval_TheRotationsFollow(t *testing.T) {
	w := newSeniorityWorld(t)
	turns := choreTurnsWorld{alice: w.alice, bob: w.bob, carol: w.carol, group: w.group, tok: w.aliceTok}
	everyone := turns.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	two := turns.createChore(t, map[string]any{"name": "Floors", "frequency": "daily", "assignment_type": "round-robin",
		"assignment_config": []any{w.alice.ID, w.bob.ID}})
	takeTurns := func(chore models.Chore) (ids []uuid.UUID) {
		require.NoError(t, testDB.QueryRow(context.Background(),
			`SELECT member_order FROM chore_rotation_states WHERE chore_id = $1`, chore.ID).Scan(&ids))
		return ids
	}
	all := takeTurns(everyone)
	require.Contains(t, all, w.carol.ID)

	require.Equal(t, http.StatusNoContent, w.remove(t, w.aliceTok, w.carol).code)
	assert.ElementsMatch(t, slices.DeleteFunc(slices.Clone(all), func(id uuid.UUID) bool { return id == w.carol.ID }), takeTurns(everyone))
	assert.ElementsMatch(t, []uuid.UUID{w.alice.ID, w.bob.ID}, takeTurns(two))

	require.Equal(t, http.StatusNoContent, w.restore(t, w.aliceTok, w.carol).code)
	assert.ElementsMatch(t, all, takeTurns(everyone))
	assert.ElementsMatch(t, []uuid.UUID{w.alice.ID, w.bob.ID}, takeTurns(two), "a chore of two stays theirs")

	require.Equal(t, http.StatusNoContent, w.remove(t, w.aliceTok, w.bob).code)
	assert.Equal(t, []uuid.UUID{w.alice.ID}, takeTurns(two))
}

func TestRemoval_UndoIsForRemovalsOnly(t *testing.T) {
	w := newSeniorityWorld(t)
	require.Equal(t, 204, w.call(t, w.groups, http.MethodDelete, w.member(w.carol.ID.String()), nil, w.carolTok).code)
	assert.Equal(t, &httpResult{code: 409, reason: "not_removed"}, strip(w.restore(t, w.aliceTok, w.carol)))

	newcomer := createTestUser(t, "newcomer-sen@example.com", "Password123!")
	addTestMembership(t, w.group.ID, newcomer.ID, "member")
	require.Equal(t, 204, w.remove(t, w.aliceTok, w.bob).code)
	assert.Equal(t, &httpResult{code: 403, reason: "moved_in_before_you"}, strip(w.restore(t, generateTestToken(newcomer.ID), w.bob)))
	assert.Equal(t, 404, w.restore(t, w.aliceTok, w.stranger).code)
}

// --- A removed person keeps their money -------------------------------------

// Carol, removed, reads the expenses and payments she is in and her own
// balance, records a payment, and sees nothing else of the household.
func TestFormerMember_ReadsOnlyTheirOwnMoney(t *testing.T) {
	w := newSeniorityWorld(t)
	withCarol := w.expense(t, w.aliceTok, w.alice, w.alice, w.carol)
	w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)
	code, _ := w.settle(t, w.bobTok, w.bob, w.alice)
	require.Equal(t, 201, code)
	require.Equal(t, 204, w.remove(t, w.aliceTok, w.carol).code)
	g := w.group.ID.String()

	rec := execRequest(t, w.money, http.MethodGet, "/api/v1/expenses?group_id="+g, nil, w.carolTok)
	requireStatus(t, rec, http.StatusOK)
	var expenses []models.Expense
	parseJSONResponse(t, rec, &expenses)
	require.Len(t, expenses, 1)
	assert.Equal(t, withCarol.ID, expenses[0].ID)

	rec = execRequest(t, w.money, http.MethodGet, "/api/v1/finance/summary?group_id="+g, nil, w.carolTok)
	requireStatus(t, rec, http.StatusOK)
	var summary models.FinanceSummary
	parseJSONResponse(t, rec, &summary)
	require.Len(t, summary.Balances, 1, "only her own balance")
	assert.Equal(t, w.carol.ID, summary.Balances[0].UserID)
	assert.Equal(t, int64(-1500), summary.Balances[0].Total)

	rec = execRequest(t, w.money, http.MethodGet, "/api/v1/finance/settlements?group_id="+g, nil, w.carolTok)
	requireStatus(t, rec, http.StatusOK)
	var settlements []models.Settlement
	parseJSONResponse(t, rec, &settlements)
	assert.Empty(t, settlements, "bob's payment to alice is none of hers")

	code, _ = w.settle(t, w.carolTok, w.carol, w.alice)
	assert.Equal(t, 201, code, "she can still settle up")

	rec = execRequest(t, w.money, http.MethodGet, "/api/v1/finance/former-households", nil, w.carolTok)
	requireStatus(t, rec, http.StatusOK)
	var former []models.FormerHousehold
	parseJSONResponse(t, rec, &former)
	require.Len(t, former, 1)
	assert.Equal(t, w.group.ID, former[0].GroupID)
	require.Len(t, former[0].People, 1)
	assert.Equal(t, w.alice.ID, former[0].People[0].UserID)

	assert.Equal(t, 403, w.call(t, w.groups, http.MethodGet, "/api/v1/groups/"+g+"/members", nil, w.carolTok).code)
	assert.Equal(t, 403, w.call(t, w.activity, http.MethodGet, "/api/v1/activity?group_id="+g, nil, w.carolTok).code)
	assert.Equal(t, 403, w.call(t, w.money, http.MethodPost, "/api/v1/expenses", map[string]any{
		"group_id": w.group.ID, "payer_id": w.carol.ID, "amount": 100, "currency": "EUR", "description": "x",
		"split_user_ids": []uuid.UUID{w.carol.ID},
	}, w.carolTok).code, "no new expenses")
	assert.Equal(t, 403, w.call(t, w.money, http.MethodGet, "/api/v1/expenses?group_id="+g, nil, w.strangerTok).code)
	rec = execRequest(t, w.money, http.MethodGet, "/api/v1/finance/former-households", nil, w.strangerTok)
	requireStatus(t, rec, http.StatusOK)
	assert.JSONEq(t, "[]", rec.Body.String())
}

// --- The owner's case (2026-12-18) ----------------------------------------

// A guest starts Home; an account joins; the guest is lost. A week later
// the account removes the guest, and nothing else ever waited on them.
func TestSeniority_TheOwnersCase(t *testing.T) {
	clearTables(t)
	groups := newStayRouter(t)
	money, _ := newFinanceRouter(t)
	guest := createTestUser(t, "lost-guest@example.com", "Password123!")
	execSQL(t, `UPDATE users SET is_guest = true, guest_last_seen_at = now() WHERE id = $1`, guest.ID)
	guestTok := generateTestToken(guest.ID)
	rec := execRequest(t, groups, http.MethodPost, "/api/v1/groups", map[string]any{"name": "Home", "currency": "EUR"}, guestTok)
	requireStatus(t, rec, http.StatusCreated)
	var home models.Group
	parseJSONResponse(t, rec, &home)
	gid := home.ID
	owner := createTestUser(t, "owner-sen@example.com", "Password123!")
	ownerTok := generateTestToken(owner.ID)
	requireStatus(t, joinViaAPI(t, groups, ownerTok, mintInviteViaAPI(t, groups, guestTok, gid)), http.StatusOK)
	rec = execRequest(t, money, http.MethodPost, "/api/v1/expenses", map[string]any{
		"group_id": gid, "payer_id": guest.ID, "amount": 2000, "currency": "EUR", "description": "Milk",
		"split_user_ids": []uuid.UUID{guest.ID, owner.ID},
	}, guestTok)
	requireStatus(t, rec, http.StatusCreated)
	var milk models.Expense
	parseJSONResponse(t, rec, &milk)

	members := "/api/v1/groups/" + gid.String() + "/members/"
	// The guest is lost: the session is gone, nobody signs in as them.
	requireStatus(t, execRequest(t, groups, http.MethodDelete, members+guest.ID.String(), nil, ownerTok), http.StatusForbidden)

	// Things that waited on an admin wait on nobody.
	requireStatus(t, execRequest(t, groups, http.MethodPatch, "/api/v1/groups/"+gid.String(), map[string]any{"name": "Our flat"}, ownerTok), http.StatusOK)
	requireStatus(t, execRequest(t, money, http.MethodDelete, "/api/v1/expenses/"+milk.ID.String(), nil, ownerTok), http.StatusNoContent)

	execSQL(t, `UPDATE users SET guest_last_seen_at = now() - INTERVAL '7 days 1 hour' WHERE id = $1`, guest.ID)
	requireStatus(t, execRequest(t, groups, http.MethodDelete, members+guest.ID.String(), nil, ownerTok), http.StatusNoContent)

	rec = execRequest(t, groups, http.MethodGet, "/api/v1/groups/"+gid.String()+"/members", nil, ownerTok)
	requireStatus(t, rec, http.StatusOK)
	var roster []models.GroupMemberProfile
	parseJSONResponse(t, rec, &roster)
	require.Len(t, roster, 1)
	assert.Equal(t, "admin", roster[0].Role, "an older app shows the account as running the household")
	requireStatus(t, execRequest(t, groups, http.MethodDelete, "/api/v1/groups/"+gid.String(), nil, ownerTok), http.StatusNoContent)
}

// strip keeps of an answer what these tests compare: status and reason.
func strip(r *httpResult) *httpResult {
	return &httpResult{code: r.code, reason: r.reason}
}
