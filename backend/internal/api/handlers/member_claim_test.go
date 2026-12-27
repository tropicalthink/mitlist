package handlers

import (
	"context"
	"encoding/json"
	"net/http"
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
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// "That was me" (plans/071, D-83): someone who came back says a lost guest
// was them, a housemate confirms, and the guest's part of the household
// becomes theirs.

type claimWorld struct {
	seniorityWorld
	claims chi.Router
	svc    *services.MemberClaimService
}

func newClaimWorld(t *testing.T) claimWorld {
	t.Helper()
	w := claimWorld{seniorityWorld: newSeniorityWorld(t)}
	w.svc = services.NewMemberClaimService(repositories.NewMemberClaimRepository(testDB), newTestFinanceRepo(), newTestGroupRepo())
	w.claims = chi.NewRouter()
	w.claims.Use(testAuthMiddleware)
	w.claims.Route("/api/v1", NewMemberClaimHandler(w.svc).RegisterRoutes)
	return w
}

func (w claimWorld) claim(t *testing.T, by string, guest *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.claims, http.MethodPost, w.member(guest.ID.String()+"/claim"), nil, by)
}

func (w claimWorld) confirm(t *testing.T, by string, guest *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.claims, http.MethodPost, w.member(guest.ID.String()+"/claim/confirm"), nil, by)
}

func (w claimWorld) refuse(t *testing.T, by string, guest *models.User) *httpResult {
	t.Helper()
	return w.call(t, w.claims, http.MethodDelete, w.member(guest.ID.String()+"/claim"), nil, by)
}

// nets is each member's balance in the household (what the Money tab shows).
func (w claimWorld) nets(t *testing.T) map[uuid.UUID]int64 {
	t.Helper()
	aggregates, err := newTestFinanceRepo().GetGroupBalanceAggregates(context.Background(), w.group.ID)
	require.NoError(t, err)
	out := map[uuid.UUID]int64{}
	for _, a := range aggregates {
		if net := a.ExpensePaid + a.SettledOut - a.SplitOwed - a.SettledIn; net != 0 {
			out[a.UserID] = net
		}
	}
	return out
}

// age moves the open claim on guest back by ago, the guest's last use with
// it (three hours before the claim), as if that time had passed.
func (w claimWorld) age(t *testing.T, guest *models.User, ago string) {
	t.Helper()
	execSQL(t, `UPDATE member_claims SET created_at = now() - $2::interval WHERE guest_id = $1 AND ended_at IS NULL`, guest.ID, ago)
	execSQL(t, `UPDATE users SET guest_last_seen_at = now() - $2::interval - interval '3 hours' WHERE id = $1`, guest.ID, ago)
}

func (w claimWorld) outcome(t *testing.T, guest *models.User) string {
	t.Helper()
	var outcome string
	require.NoError(t, testDB.QueryRow(context.Background(), `
		SELECT COALESCE(outcome, 'open') FROM member_claims WHERE group_id = $1 AND guest_id = $2
		ORDER BY created_at DESC LIMIT 1`, w.group.ID, guest.ID).Scan(&outcome))
	return outcome
}

func (w claimWorld) confirmedPayment(t *testing.T, token string, from, to *models.User, amount int64) models.Settlement {
	t.Helper()
	code, s := recordSettlement(t, w.money, w.group.ID, from.ID, to.ID, amount, token)
	require.Equal(t, http.StatusCreated, code)
	execSQL(t, `UPDATE settlements SET status = 'confirmed' WHERE id = $1`, s.ID)
	return s
}

// The owner's case: alice made the household as a guest on a phone she lost;
// she is back as carol. Bob confirms. Nobody else's balance moves, carol's is
// the two added, a payment between the two is gone, a shared expense keeps
// one share for her, and she keeps alice's move-in day.
func TestThatWasMe_MergeKeepsEveryBalance(t *testing.T) {
	w := newClaimWorld(t)
	w.expense(t, w.aliceTok, w.alice, w.alice, w.bob, w.carol)
	both := w.expense(t, w.carolTok, w.carol, w.alice, w.carol)
	w.expense(t, w.bobTok, w.bob, w.bob, w.carol)
	w.confirmedPayment(t, w.aliceTok, w.alice, w.carol, 700)
	w.confirmedPayment(t, w.aliceTok, w.alice, w.bob, 400)
	w.setGuest(t, w.alice, 3*time.Hour)

	before := w.nets(t)
	require.NotZero(t, before[w.alice.ID])

	assert.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	assert.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)
	assert.Equal(t, models.ClaimMerged, w.outcome(t, w.alice))

	after := w.nets(t)
	assert.Equal(t, before[w.bob.ID], after[w.bob.ID], "bob's balance does not move")
	assert.Equal(t, before[w.carol.ID]+before[w.alice.ID], after[w.carol.ID], "carol's is the two added")
	assert.Zero(t, after[w.alice.ID])
	var sum int64
	for _, n := range after {
		sum += n
	}
	assert.Zero(t, sum)

	var shares []int64
	rows, err := testDB.Query(context.Background(), `SELECT amount FROM splits WHERE expense_id = $1`, both.ID)
	require.NoError(t, err)
	for rows.Next() {
		var a int64
		require.NoError(t, rows.Scan(&a))
		shares = append(shares, a)
	}
	assert.Equal(t, []int64{3000}, shares, "carol's share and alice's became one")

	var between, toBob int
	require.NoError(t, testDB.QueryRow(context.Background(), `
		SELECT count(*) FILTER (WHERE from_user_id = $2 OR to_user_id = $2),
		       count(*) FILTER (WHERE from_user_id = $3 AND to_user_id = $4)
		FROM settlements WHERE group_id = $1`, w.group.ID, w.alice.ID, w.carol.ID, w.bob.ID).Scan(&between, &toBob))
	assert.Zero(t, between, "nothing names alice any more")
	assert.Equal(t, 1, toBob, "alice's payment to bob is carol's")

	assert.False(t, w.lives(t, w.alice))
	var mergedInto uuid.UUID
	var firstJoined time.Time
	require.NoError(t, testDB.QueryRow(context.Background(), `
		SELECT g.merged_into, c.first_joined_at FROM group_memberships g, group_memberships c
		WHERE g.group_id = $1 AND g.user_id = $2 AND c.group_id = $1 AND c.user_id = $3 AND c.left_at IS NULL`,
		w.group.ID, w.alice.ID, w.carol.ID).Scan(&mergedInto, &firstJoined))
	assert.Equal(t, w.carol.ID, mergedInto)
	assert.WithinDuration(t, w.movedIn[w.alice.ID], firstJoined, time.Second, "carol keeps alice's move-in day")
	roster := w.roster(t, w.bobTok, "")
	assert.Equal(t, "admin", roster[w.carol.ID].Role, "and with it the first place (what older apps read)")
}

// A cookbook shared with the household can only be changed by its owner, so
// the guest's becomes the claimer's; one of their own stays with the guest.
func TestThatWasMe_TheHouseholdsCookbookFollows(t *testing.T) {
	w := newClaimWorld(t)
	shared, own := uuid.New(), uuid.New()
	execSQL(t, `INSERT INTO collections (id, user_id, group_id, name) VALUES ($1, $2, $3, 'Ours')`, shared, w.alice.ID, w.group.ID)
	execSQL(t, `INSERT INTO collections (id, user_id, name) VALUES ($1, $2, 'Mine')`, own, w.alice.ID)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)

	owner := func(id uuid.UUID) (u uuid.UUID) {
		require.NoError(t, testDB.QueryRow(context.Background(), `SELECT user_id FROM collections WHERE id = $1`, id).Scan(&u))
		return u
	}
	assert.Equal(t, w.carol.ID, owner(shared))
	assert.Equal(t, w.alice.ID, owner(own))
}

// Who can be claimed, by whom, and when.
func TestThatWasMe_Refusals(t *testing.T) {
	w := newClaimWorld(t)
	assert.Equal(t, services.ReasonNotAGuest, w.claim(t, w.carolTok, w.bob).reason, "an account signs in again")
	w.setGuest(t, w.alice, 30*time.Minute)
	assert.Equal(t, services.ReasonSeenRecently, w.claim(t, w.carolTok, w.alice).reason)
	w.setGuest(t, w.alice, 3*time.Hour)
	assert.Equal(t, http.StatusForbidden, w.claim(t, w.strangerTok, w.alice).code)
	assert.Equal(t, http.StatusBadRequest, w.claim(t, w.aliceTok, w.alice).code)
	w.setGuest(t, w.alice, 3*time.Hour) // that request was alice using the app

	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	assert.Equal(t, services.ReasonAlreadyClaimed, w.claim(t, w.bobTok, w.alice).reason)
	assert.Equal(t, http.StatusForbidden, w.confirm(t, w.carolTok, w.alice).code, "not your own claim")
	assert.Equal(t, http.StatusForbidden, w.confirm(t, w.aliceTok, w.alice).code, "nor the guest")
	w.setGuest(t, w.alice, 3*time.Hour) // that request was alice using the app

	assert.Equal(t, http.StatusNoContent, w.refuse(t, w.bobTok, w.alice).code)
	assert.Equal(t, models.ClaimRefused, w.outcome(t, w.alice))
	assert.Equal(t, services.ReasonClaimedRecently, w.claim(t, w.carolTok, w.alice).reason, "a no holds for 30 days")
	assert.Equal(t, services.ReasonNotClaimed, w.confirm(t, w.bobTok, w.alice).reason)
	execSQL(t, `UPDATE member_claims SET ended_at = now() - interval '31 days' WHERE guest_id = $1`, w.alice.ID)
	again := w.claim(t, w.carolTok, w.alice)
	assert.Equal(t, http.StatusCreated, again.code, "and not longer: %s", again.reason)
	assert.True(t, w.lives(t, w.alice))
}

// The claimer taking it back leaves no quiet.
func TestThatWasMe_WithdrawnClaimCanBeMadeAgain(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	assert.Equal(t, http.StatusNoContent, w.refuse(t, w.carolTok, w.alice).code)
	assert.Equal(t, models.ClaimWithdrawn, w.outcome(t, w.alice))
	assert.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
}

// Any sign of the guest after the claim ends it: it was not them.
func TestThatWasMe_TheGuestComingBackEndsIt(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	execSQL(t, `UPDATE users SET guest_last_seen_at = now() + interval '1 second' WHERE id = $1`, w.alice.ID)
	assert.Equal(t, services.ReasonGuestReturned, w.confirm(t, w.bobTok, w.alice).reason)
	assert.Equal(t, models.ClaimReturned, w.outcome(t, w.alice))
	assert.True(t, w.lives(t, w.alice))
}

// A guest who saves their account (Apple, Google, an email) while a claim is
// open is there, and using it: neither a housemate's yes nor the job may
// merge them away, though an account has no guest's last use to compare.
func TestThatWasMe_AGuestWhoSavedTheirAccountIsBack(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	execSQL(t, `UPDATE users SET is_guest = FALSE WHERE id = $1`, w.alice.ID)

	res := w.call(t, w.claims, http.MethodGet, "/api/v1/groups/"+w.group.ID.String()+"/claims", nil, w.bobTok)
	require.Equal(t, http.StatusOK, res.code)
	var open models.MemberClaims
	require.NoError(t, json.Unmarshal(res.body, &open))
	assert.Empty(t, open.Claims, "nobody is asked about it any more")
	assert.Equal(t, services.ReasonGuestReturned, w.confirm(t, w.bobTok, w.alice).reason)
	assert.Equal(t, models.ClaimReturned, w.outcome(t, w.alice))
	assert.True(t, w.lives(t, w.alice))

	w = newClaimWorld(t)
	execSQL(t, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.bob.ID)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	execSQL(t, `UPDATE users SET is_guest = FALSE WHERE id = $1`, w.alice.ID)
	merged, err := w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.Zero(t, merged)
	assert.Equal(t, models.ClaimReturned, w.outcome(t, w.alice), "at the job's next run, not a day later")
	assert.True(t, w.lives(t, w.alice))
}

// The job's merge, like a housemate's yes, takes the guest out of the chore
// rotations: a later turn must not go to an account nobody has.
func TestThatWasMe_TheJobsMergeLeavesNoTurnsForTheGuest(t *testing.T) {
	w := newClaimWorld(t)
	execSQL(t, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.bob.ID)
	rec := execRequest(t, w.chores, http.MethodPost, "/api/v1/chores", map[string]any{
		"group_id": w.group.ID, "name": "Bins", "frequency": "daily", "assignment_type": "round-robin",
	}, w.aliceTok)
	requireStatus(t, rec, http.StatusCreated)
	var chore models.Chore
	parseJSONResponse(t, rec, &chore)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	w.age(t, w.alice, "25 hours")

	jobs.NewMemberClaims(testDB, nil, logger.New("test")).Run()
	require.False(t, w.lives(t, w.alice))

	var order []uuid.UUID
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT member_order FROM chore_rotation_states WHERE chore_id = $1`, chore.ID).Scan(&order))
	assert.Equal(t, []uuid.UUID{w.carol.ID}, order)
}

// What the guest ticked and said thanks for is the claimer's, once; thanks
// between the two would be to oneself, and is gone.
func TestThatWasMe_TicksAndThanks(t *testing.T) {
	w := newClaimWorld(t)
	do := func(method, path string, body any, token string, out any) {
		t.Helper()
		rec := execRequest(t, w.chores, method, "/api/v1/chores"+path, body, token)
		require.Less(t, rec.Code, 300, rec.Body.String())
		if out != nil {
			parseJSONResponse(t, rec, out)
		}
	}
	read := func() (c models.CurrentChore) {
		t.Helper()
		var all []models.CurrentChore
		do(http.MethodGet, "/current?include=plan&group_id="+w.group.ID.String(), nil, w.bobTok, &all)
		require.Len(t, all, 1)
		return all[0]
	}
	var chore models.Chore
	do(http.MethodPost, "", map[string]any{"group_id": w.group.ID, "name": "Bins", "frequency": "daily"}, w.aliceTok, &chore)
	path := "/" + chore.ID.String()
	var part models.ChoreSubtask
	do(http.MethodPost, path+"/subtasks", map[string]any{"title": "Rinse"}, w.aliceTok, &part)
	do(http.MethodPost, path+"/complete", map[string]any{}, w.bobTok, nil)
	do(http.MethodPost, path+"/complete", map[string]any{}, w.carolTok, nil)
	do(http.MethodPatch, "/subtasks/"+part.ID.String(), map[string]any{"completed": true}, w.aliceTok, nil)
	marks := read().Marks
	require.Len(t, marks, 2)
	bobs, carols := path+"/turns/"+marks[0].ID.String()+"/thanks", path+"/turns/"+marks[1].ID.String()+"/thanks"
	do(http.MethodPut, bobs, nil, w.aliceTok, nil)
	do(http.MethodPut, bobs, nil, w.carolTok, nil)
	do(http.MethodPut, carols, nil, w.aliceTok, nil)
	do(http.MethodPut, carols, nil, w.bobTok, nil)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)

	after := read()
	assert.Equal(t, []uuid.UUID{w.carol.ID}, after.Marks[0].Thanks)
	assert.Equal(t, []uuid.UUID{w.bob.ID}, after.Marks[1].Thanks)
	assert.Equal(t, w.carol.ID, *after.Subtasks[0].TickedBy)
}

// A payment to the guest from a phone that had not heard of the merge
// (offline, an old screen) is the claimer's: on the guest it would be a debt
// nobody can ever settle.
func TestThatWasMe_APaymentToTheGuestAfterTheMergeIsTheClaimers(t *testing.T) {
	w := newClaimWorld(t)
	w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)
	require.Equal(t, map[uuid.UUID]int64{w.bob.ID: -1500, w.carol.ID: 1500}, w.nets(t))

	code, s := recordSettlement(t, w.money, w.group.ID, w.bob.ID, w.alice.ID, 1500, w.bobTok)
	require.Equal(t, http.StatusCreated, code)
	assert.Equal(t, w.carol.ID, s.ToUserID)
	assert.Equal(t, models.SettlementStatusPending, s.Status, "carol lives there and confirms it herself")
	rec := execRequest(t, w.money, http.MethodPost, "/api/v1/finance/settlements/"+s.ID.String()+"/confirm", nil, w.carolTok)
	require.Less(t, rec.Code, 300, rec.Body.String())
	assert.Empty(t, w.nets(t), "everyone is even")

	// Moved in again as themselves and out again, the money is their own.
	require.NoError(t, newTestGroupRepo().CreateMembership(context.Background(),
		&models.GroupMembership{GroupID: w.group.ID, UserID: w.alice.ID, Role: "member"}))
	execSQL(t, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.alice.ID)
	code, s = recordSettlement(t, w.money, w.group.ID, w.bob.ID, w.alice.ID, 100, w.bobTok)
	require.Equal(t, http.StatusCreated, code)
	assert.Equal(t, w.alice.ID, s.ToUserID)
}

// What a phone made offline before it heard of the merge names the guest
// still: it is taken as naming the claimer, the guest's share on top of the
// claimer's own, as the merge does with what it finds. A refusal would leave
// it on that phone for good.
func TestThatWasMe_WhatNamesTheGuestAfterTheMergeIsTheClaimers(t *testing.T) {
	w := newClaimWorld(t)
	kept := w.expense(t, w.bobTok, w.bob, w.bob)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)
	send := func(router http.Handler, method, path string, body map[string]any, out any) {
		t.Helper()
		body["group_id"] = w.group.ID
		if method == http.MethodPatch {
			delete(body, "group_id")
		}
		rec := execRequest(t, router, method, "/api/v1"+path, body, w.bobTok)
		require.Less(t, rec.Code, 300, rec.Body.String())
		if out != nil {
			parseJSONResponse(t, rec, out)
		}
	}
	shares := func(id uuid.UUID) map[uuid.UUID]int64 {
		splits, err := newTestFinanceRepo().ListSplitsByExpense(context.Background(), id)
		require.NoError(t, err)
		out := map[uuid.UUID]int64{}
		for _, s := range splits {
			assert.Zero(t, out[s.UserID], "one share each")
			out[s.UserID] = s.Amount
		}
		return out
	}

	var made models.Expense
	send(w.money, http.MethodPost, "/expenses", map[string]any{"payer_id": w.alice.ID, "amount": 900, "currency": "EUR",
		"description": "Shop", "split_user_ids": []uuid.UUID{w.alice.ID, w.bob.ID, w.carol.ID}}, &made)
	assert.Equal(t, w.carol.ID, made.PayerID)
	assert.Equal(t, map[uuid.UUID]int64{w.bob.ID: 300, w.carol.ID: 600}, shares(made.ID))
	assert.Equal(t, map[uuid.UUID]int64{w.bob.ID: -300, w.carol.ID: 300}, w.nets(t))

	send(w.money, http.MethodPatch, "/expenses/"+kept.ID.String(), map[string]any{"split_mode": "amount", "splits": []any{
		map[string]any{"user_id": w.alice.ID, "amount": 1000}, map[string]any{"user_id": w.bob.ID, "amount": 2000}}}, nil)
	assert.Equal(t, map[uuid.UUID]int64{w.bob.ID: 2000, w.carol.ID: 1000}, shares(kept.ID))

	var bill models.RecurringExpense
	send(w.money, http.MethodPost, "/recurring-expenses", map[string]any{"payer_id": w.alice.ID, "amount": 6000, "currency": "EUR",
		"description": "Internet", "frequency": "monthly", "next_due": time.Now().UTC().Add(72 * time.Hour).Format(time.RFC3339),
		"split_mode": "exact", "split_inputs": []any{map[string]any{"user_id": w.alice.ID, "amount": 2000},
			map[string]any{"user_id": w.bob.ID, "amount": 1000}, map[string]any{"user_id": w.carol.ID, "amount": 3000}}}, &bill)
	assert.Equal(t, w.carol.ID, bill.PayerID)
	assert.ElementsMatch(t, []models.RecurringSplitInput{{UserID: w.bob.ID, Amount: 1000}, {UserID: w.carol.ID, Amount: 5000}}, bill.SplitInputs)

	var chore models.Chore
	send(w.chores, http.MethodPost, "/chores", map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin",
		"assignment_config": []uuid.UUID{w.alice.ID, w.bob.ID}}, &chore)
	assert.ElementsMatch(t, []uuid.UUID{w.carol.ID, w.bob.ID}, chore.AssignmentConfig)
	send(w.chores, http.MethodPatch, "/chores/"+chore.ID.String()+"/pending", map[string]any{"assignee_id": w.alice.ID}, nil)
	assert.Equal(t, w.carol.ID, pendingTurn(t, w.chores, w.bobTok, w.group.ID, chore.ID).UserID)

	// Someone the household does not know is still refused.
	rec := execRequest(t, w.money, http.MethodPost, "/api/v1/expenses", map[string]any{"group_id": w.group.ID, "payer_id": w.bob.ID,
		"amount": 900, "currency": "EUR", "description": "Shop", "split_user_ids": []uuid.UUID{uuid.New()}}, w.bobTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code)
}

// The awkward sums: both in one expense split by exact amounts, shares and
// percentages, another currency with a rounded rate, the guest paying what
// the claimer owes alone, and payments still waiting.
func TestThatWasMe_MergeKeepsAwkwardBalances(t *testing.T) {
	w := newClaimWorld(t)
	add := func(token string, payer *models.User, amount int64, extra map[string]any) {
		body := map[string]any{"group_id": w.group.ID, "payer_id": payer.ID, "amount": amount, "currency": "EUR", "description": "Shop"}
		for k, v := range extra {
			body[k] = v
		}
		requireStatus(t, execRequest(t, w.money, http.MethodPost, "/api/v1/expenses", body, token), http.StatusCreated)
	}
	part := func(u *models.User, key string, v any) map[string]any { return map[string]any{"user_id": u.ID, key: v} }
	add(w.aliceTok, w.alice, 1001, map[string]any{"split_mode": "amount", "splits": []any{
		part(w.alice, "amount", 334), part(w.bob, "amount", 333), part(w.carol, "amount", 334)}})
	add(w.bobTok, w.bob, 1000, map[string]any{"split_mode": "percentage", "splits": []any{
		part(w.alice, "percentage", 3333), part(w.bob, "percentage", 3333), part(w.carol, "percentage", 3334)}})
	add(w.carolTok, w.carol, 1000, map[string]any{"split_mode": "shares", "splits": []any{
		part(w.alice, "shares", 2), part(w.bob, "shares", 3), part(w.carol, "shares", 2)}})
	add(w.aliceTok, w.alice, 1999, map[string]any{"split_user_ids": []uuid.UUID{w.carol.ID}})
	add(w.bobTok, w.bob, 777, map[string]any{"currency": "USD", "fx_rate": 0.9137,
		"split_user_ids": []uuid.UUID{w.alice.ID, w.bob.ID, w.carol.ID}})
	w.confirmedPayment(t, w.aliceTok, w.alice, w.carol, 250)
	code, pending := recordSettlement(t, w.money, w.group.ID, w.alice.ID, w.bob.ID, 111, w.aliceTok)
	require.Equal(t, http.StatusCreated, code)
	w.setGuest(t, w.alice, 3*time.Hour)

	before := w.nets(t)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)
	after := w.nets(t)
	assert.Equal(t, before[w.bob.ID], after[w.bob.ID])
	assert.Equal(t, before[w.alice.ID]+before[w.carol.ID], after[w.carol.ID])
	assert.Equal(t, -after[w.bob.ID], after[w.carol.ID])

	rec := execRequest(t, w.money, http.MethodPost, "/api/v1/finance/settlements/"+pending.ID.String()+"/confirm", nil, w.bobTok)
	require.Less(t, rec.Code, 300, rec.Body.String())
	assert.Equal(t, after[w.carol.ID]+111, w.nets(t)[w.carol.ID], "the waiting payment is hers")
}

// In a household of only the two, nobody can confirm: it completes after a
// day with no sign of the guest.
func TestThatWasMe_HouseholdOfTwoCompletesAfterADay(t *testing.T) {
	w := newClaimWorld(t)
	w.expense(t, w.aliceTok, w.alice, w.alice, w.carol)
	execSQL(t, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.bob.ID)
	w.setGuest(t, w.alice, 3*time.Hour)

	// The review before it says so too: no housemate is there to confirm.
	rec := execRequest(t, w.claims, http.MethodGet, w.member(w.alice.ID.String()+"/claim"), nil, w.carolTok)
	requireStatus(t, rec, http.StatusOK)
	var before models.MemberClaimPreview
	parseJSONResponse(t, rec, &before)
	require.NotNil(t, before.CompletesAt)
	assert.WithinDuration(t, time.Now().Add(24*time.Hour), *before.CompletesAt, time.Minute)

	res := w.claim(t, w.carolTok, w.alice)
	require.Equal(t, http.StatusCreated, res.code)
	var view models.MemberClaimView
	require.NoError(t, json.Unmarshal(res.body, &view))
	require.NotNil(t, view.CompletesAt)
	assert.WithinDuration(t, time.Now().Add(24*time.Hour), *view.CompletesAt, time.Minute)

	merged, err := w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.Zero(t, merged, "not before the day is over")
	assert.True(t, w.lives(t, w.alice))

	w.age(t, w.alice, "25 hours")
	merged, err = w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.Equal(t, 1, merged)
	assert.False(t, w.lives(t, w.alice))
	assert.Empty(t, w.nets(t), "the only expense was between the two")
}

// A claim in a bigger household waits for a housemate, and lapses after two
// weeks of nobody answering.
func TestThatWasMe_UnansweredClaimLapses(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	w.age(t, w.alice, "2 days")
	merged, err := w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.Zero(t, merged, "bob has not said yes")
	assert.Equal(t, "open", w.outcome(t, w.alice))

	w.age(t, w.alice, "15 days")
	_, err = w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.Equal(t, models.ClaimLapsed, w.outcome(t, w.alice))
	assert.True(t, w.lives(t, w.alice))
}

// GET /groups/{id}/claims says who may be claimed and what each reader may
// do; the preview shows the balance and the move-in day before anyone agrees.
func TestThatWasMe_ListAndPreview(t *testing.T) {
	w := newClaimWorld(t)
	w.expense(t, w.aliceTok, w.alice, w.alice, w.bob)
	w.setGuest(t, w.alice, 3*time.Hour)

	list := func(tok string) models.MemberClaims {
		rec := execRequest(t, w.claims, http.MethodGet, "/api/v1/groups/"+w.group.ID.String()+"/claims", nil, tok)
		requireStatus(t, rec, http.StatusOK)
		var out models.MemberClaims
		parseJSONResponse(t, rec, &out)
		return out
	}
	assert.Equal(t, []uuid.UUID{w.alice.ID}, list(w.carolTok).Claimable)
	assert.Empty(t, list(w.carolTok).Claims)

	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	bobs := list(w.bobTok)
	require.Len(t, bobs.Claims, 1)
	assert.True(t, bobs.Claims[0].CanConfirm)
	assert.True(t, bobs.Claims[0].CanRefuse)
	assert.False(t, bobs.Claims[0].CanWithdraw)
	assert.Nil(t, bobs.Claims[0].CompletesAt)
	assert.Empty(t, bobs.Claimable, "alice is already claimed")
	carols := list(w.carolTok)
	assert.True(t, carols.Claims[0].CanWithdraw)
	assert.False(t, carols.Claims[0].CanConfirm)

	rec := execRequest(t, w.claims, http.MethodGet, w.member(w.alice.ID.String()+"/claim"), nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var p models.MemberClaimPreview
	parseJSONResponse(t, rec, &p)
	assert.Equal(t, w.carol.ID, p.ClaimerID)
	assert.Equal(t, 1, p.Expenses)
	assert.Equal(t, w.nets(t)[w.alice.ID], p.Balance)
	assert.Equal(t, "EUR", p.Currency)
	assert.WithinDuration(t, w.movedIn[w.alice.ID], p.MovedInAt, time.Second)
}

// The feed tells the household, only to an app that asks for member_merge.
func TestThatWasMe_TheFeed(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)

	kinds := func(include string) []string {
		rec := execRequest(t, w.activity, http.MethodGet,
			"/api/v1/activity?group_id="+w.group.ID.String()+"&include="+include+"&limit=50", nil, w.bobTok)
		requireStatus(t, rec, http.StatusOK)
		var page struct {
			Events []models.ActivityEvent `json:"events"`
		}
		parseJSONResponse(t, rec, &page)
		var out []string
		for _, e := range page.Events {
			switch e.Type {
			case models.ActivityTypeMemberClaimed, models.ActivityTypeMemberMerged, models.ActivityTypeMemberLeft:
				out = append(out, string(e.Type))
			}
		}
		return out
	}
	assert.Equal(t, []string{"member_merged", "member_claimed"}, kinds("household,member_left,member_merge"))
	assert.Equal(t, []string{"member_left"}, kinds("household,member_left"), "an older app reads it as leaving")
}

// A repeating expense follows the guest too: the payer, and their place in a
// chosen split, adding up where both were in it.
func TestThatWasMe_RepeatingExpensesFollow(t *testing.T) {
	w := newClaimWorld(t)
	repeat := func(inputs ...map[string]any) uuid.UUID {
		rec := execRequest(t, w.money, http.MethodPost, "/api/v1/recurring-expenses", map[string]any{
			"group_id": w.group.ID, "payer_id": w.alice.ID, "amount": 6000, "currency": "EUR", "description": "Internet",
			"frequency": "monthly", "next_due": time.Now().UTC().Add(72 * time.Hour).Format(time.RFC3339),
			"split_mode": "exact", "split_inputs": inputs,
		}, w.aliceTok)
		requireStatus(t, rec, http.StatusCreated)
		var re models.RecurringExpense
		parseJSONResponse(t, rec, &re)
		return re.ID
	}
	both := repeat(map[string]any{"user_id": w.alice.ID, "amount": 2000}, map[string]any{"user_id": w.bob.ID, "amount": 1000},
		map[string]any{"user_id": w.carol.ID, "amount": 3000})
	guestOnly := repeat(map[string]any{"user_id": w.alice.ID, "amount": 4000}, map[string]any{"user_id": w.bob.ID, "amount": 2000})
	w.setGuest(t, w.alice, 3*time.Hour)

	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)

	read := func(id uuid.UUID) (uuid.UUID, []models.RecurringSplitInput) {
		var payer uuid.UUID
		var raw []byte
		require.NoError(t, testDB.QueryRow(context.Background(),
			`SELECT payer_id, split_inputs FROM recurring_expenses WHERE id = $1`, id).Scan(&payer, &raw))
		var inputs []models.RecurringSplitInput
		require.NoError(t, json.Unmarshal(raw, &inputs))
		return payer, inputs
	}
	payer, inputs := read(both)
	assert.Equal(t, w.carol.ID, payer)
	assert.Equal(t, []models.RecurringSplitInput{{UserID: w.bob.ID, Amount: 1000}, {UserID: w.carol.ID, Amount: 5000}}, inputs)
	payer, inputs = read(guestOnly)
	assert.Equal(t, w.carol.ID, payer)
	assert.Equal(t, []models.RecurringSplitInput{{UserID: w.carol.ID, Amount: 4000}, {UserID: w.bob.ID, Amount: 2000}}, inputs)
}

// A claim asks the other housemates and tells the guest, in the copy the
// apps render in each person's language.
func TestThatWasMe_AsksTheHousematesAndTellsTheGuest(t *testing.T) {
	w := newClaimWorld(t)
	sent := &stayDispatcher{}
	w.svc.SetDispatcher(sent)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	newsSaved(t)
	assert.Equal(t, map[string][]uuid.UUID{
		models.NotificationTemplateMemberClaimAsked: {w.bob.ID},
		models.NotificationTemplateMemberClaimYou:   {w.alice.ID},
	}, sent.sent)
}
