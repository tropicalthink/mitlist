package handlers

import (
	"context"
	"errors"
	"net/http"
	"sync"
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

func newStayRouter(t *testing.T) chi.Router {
	t.Helper()
	groupRepo := newTestGroupRepo()
	svc := services.NewGroupService(groupRepo, newTestUserRepo())
	svc.SetMemberOrderSyncer(services.NewChoreService(newTestChoreRepo(), groupRepo, newTestListRepo()))
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", NewGroupHandler(svc).RegisterRoutes)
	return r
}

func (w choreTurnsWorld) setStay(t *testing.T, by, of *models.User, leavesOn string) int {
	t.Helper()
	path := "/api/v1/groups/" + w.group.ID.String() + "/members/" + of.ID.String() + "/stay"
	if leavesOn == "" {
		return execRequest(t, newStayRouter(t), http.MethodDelete, path, nil, generateTestToken(by.ID)).Code
	}
	return execRequest(t, newStayRouter(t), http.MethodPut, path, map[string]any{"leaves_on": leavesOn}, generateTestToken(by.ID)).Code
}

func (w choreTurnsWorld) stays(t *testing.T) map[uuid.UUID]string {
	t.Helper()
	rec := execRequest(t, newStayRouter(t), http.MethodGet, "/api/v1/groups/"+w.group.ID.String()+"/members", nil, w.tok)
	requireStatus(t, rec, http.StatusOK)
	var members []models.GroupMemberProfile
	parseJSONResponse(t, rec, &members)
	out := map[uuid.UUID]string{}
	for _, m := range members {
		if m.LeavesOn != nil {
			out[m.UserID] = *m.LeavesOn
		}
	}
	return out
}

// leavesOn sets a last day the API would refuse (one already over), as time
// passing would.
func (w choreTurnsWorld) leavesOn(t *testing.T, user *models.User, day string) {
	t.Helper()
	_, err := testDB.Exec(context.Background(),
		`UPDATE group_memberships SET leaves_on = $3 WHERE group_id = $1 AND user_id = $2`, w.group.ID, user.ID, day)
	require.NoError(t, err)
}

func (w choreTurnsWorld) stillMember(t *testing.T, user *models.User) bool {
	t.Helper()
	var active bool
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT left_at IS NULL FROM group_memberships WHERE group_id = $1 AND user_id = $2`, w.group.ID, user.ID).Scan(&active))
	return active
}

// aliceLendsBob records 30.00 that alice paid for the three of them, so bob
// and carol each owe her 10.00.
func (w choreTurnsWorld) aliceLendsBob(t *testing.T) {
	t.Helper()
	ctx := context.Background()
	expense := uuid.New()
	_, err := testDB.Exec(ctx, `INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency)
		VALUES ($1, $2, $3, 3000, 3000, 'Shop', 'food', 'EUR')`, expense, w.group.ID, w.alice.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, `INSERT INTO splits (expense_id, group_id, user_id, amount) VALUES ($1, $5, $2, 1000), ($1, $5, $3, 1000), ($1, $5, $4, 1000)`,
		expense, w.alice.ID, w.bob.ID, w.carol.ID, w.group.ID)
	require.NoError(t, err)
}

func (w choreTurnsWorld) balance(t *testing.T, user *models.User) int64 {
	t.Helper()
	aggregates, err := repositories.NewFinanceRepo(testDB).GetGroupBalanceAggregates(context.Background(), w.group.ID)
	require.NoError(t, err)
	for _, a := range aggregates {
		if a.UserID == user.ID {
			return a.ExpensePaid + a.SettledOut - a.SplitOwed - a.SettledIn
		}
	}
	return 0
}

// A member sets their own last day, and that of anyone who moved in after
// them; someone who moved in before them they can only say moved out (D-82).
// Housemates see it in the member list, and clearing it means staying.
func TestMemberStay_SetByThemselvesOrWhoMovedInBefore(t *testing.T) {
	w := newChoreTurnsWorld(t)
	inThreeWeeks := awayDay(21)

	assert.Equal(t, http.StatusOK, w.setStay(t, w.bob, w.bob, inThreeWeeks))
	assert.Equal(t, http.StatusForbidden, w.setStay(t, w.carol, w.bob, awayDay(30)), "bob moved in before carol")
	assert.Equal(t, http.StatusOK, w.setStay(t, w.bob, w.carol, inThreeWeeks))
	assert.Equal(t, http.StatusOK, w.setStay(t, w.alice, w.carol, awayDay(60)))
	assert.Equal(t, http.StatusBadRequest, w.setStay(t, w.bob, w.bob, awayDay(-2)), "a day already over")
	assert.Equal(t, http.StatusBadRequest, w.setStay(t, w.bob, w.bob, awayDay(400)), "more than a year away")
	assert.Equal(t, map[uuid.UUID]string{w.bob.ID: inThreeWeeks, w.carol.ID: awayDay(60)}, w.stays(t))

	assert.Equal(t, http.StatusOK, w.setStay(t, w.bob, w.bob, ""))
	assert.Equal(t, map[uuid.UUID]string{w.carol.ID: awayDay(60)}, w.stays(t))
}

// The only member of a household has nobody to leave it to.
func TestMemberStay_OnlyMemberCannotSetOne(t *testing.T) {
	w := newChoreTurnsWorld(t)
	_, err := testDB.Exec(context.Background(),
		`UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id <> $2`, w.group.ID, w.alice.ID)
	require.NoError(t, err)
	assert.Equal(t, http.StatusBadRequest, w.setStay(t, w.alice, w.alice, awayDay(5)))
}

// Turns due after the last day go to housemates as soon as it is set, and
// the rotation passes over the member for every day after it.
func TestMemberStay_TurnsAfterTheLastDayPassOn(t *testing.T) {
	w := newChoreTurnsWorld(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "daily", "assignment_type": "round-robin"})
	turn := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, turn)
	leaver := w.member(turn.UserID)
	_, err := testDB.Exec(context.Background(),
		`UPDATE chore_assignments SET due_date = now() + interval '5 days' WHERE id = $1`, turn.ID)
	require.NoError(t, err)

	require.Equal(t, http.StatusOK, w.setStay(t, leaver, leaver, awayDay(1)))

	after := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, after)
	assert.NotEqual(t, leaver.ID, after.UserID, "a turn due after their last day stayed with %s", leaver.Email)
	for i := 0; i < 4; i++ {
		w.post(t, "/api/v1/chores/"+chore.ID.String()+"/complete")
		next := w.details(t, chore.ID).PendingAssignment
		require.NotNil(t, next)
		if next.DueDate != nil && next.DueDate.After(time.Now().Add(48*time.Hour)) {
			assert.NotEqual(t, leaver.ID, next.UserID, "turn %d went to %s after they left", i+1, leaver.Email)
		}
	}
}

// Once the last day is over in the household the member leaves the way
// anyone leaves: their debt stays on the balances, their open turn passes on.
func TestMemberStay_EndsOnceTheLastDayIsOver(t *testing.T) {
	w := newChoreTurnsWorld(t)
	w.aliceLendsBob(t)
	chore := w.createChore(t, map[string]any{"name": "Bins", "frequency": "weekly", "assignment_type": "round-robin"})
	turn := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, turn)
	leaver := w.member(turn.UserID)
	owed := w.balance(t, leaver)
	w.leavesOn(t, leaver, "2027-01-10")
	job := jobs.NewMemberStays(testDB, nil, logger.New("test"))

	job.RunAt(time.Date(2027, time.January, 10, 23, 30, 0, 0, time.UTC))
	assert.True(t, w.stillMember(t, leaver), "left during their last day")

	job.RunAt(time.Date(2027, time.January, 11, 0, 5, 0, 0, time.UTC))
	assert.False(t, w.stillMember(t, leaver), "still a member after their last day")
	// The first turn falls to anyone, Alice too: read the household as
	// someone who still lives there.
	if leaver.ID == w.alice.ID {
		w.tok = generateTestToken(w.bob.ID)
	}
	assert.Equal(t, owed, w.balance(t, leaver), "leaving changed their balance")
	next := w.details(t, chore.ID).PendingAssignment
	require.NotNil(t, next)
	assert.NotEqual(t, leaver.ID, next.UserID, "the open turn stayed with someone who left")
	_, ok := w.stays(t)[leaver.ID]
	assert.False(t, ok, "a former member is listed with a last day")
}

// A household is never left with nobody in it: when everyone's stay ends,
// nobody's does.
func TestMemberStay_NeverEmptiesAHousehold(t *testing.T) {
	w := newChoreTurnsWorld(t)
	for _, m := range []*models.User{w.alice, w.bob, w.carol} {
		w.leavesOn(t, m, "2027-01-10")
	}
	jobs.NewMemberStays(testDB, nil, logger.New("test")).RunAt(time.Date(2027, time.January, 12, 1, 0, 0, 0, time.UTC))
	for _, m := range []*models.User{w.alice, w.bob, w.carol} {
		assert.True(t, w.stillMember(t, m), "%s left an empty household", m.Email)
	}

	w.leavesOn(t, w.alice, "2027-02-01")
	jobs.NewMemberStays(testDB, nil, logger.New("test")).RunAt(time.Date(2027, time.January, 12, 1, 0, 0, 0, time.UTC))
	assert.True(t, w.stillMember(t, w.alice))
	assert.False(t, w.stillMember(t, w.bob))
	assert.False(t, w.stillMember(t, w.carol))
}

type stayDispatcher struct {
	mu   sync.Mutex
	sent map[string][]uuid.UUID
}

func (d *stayDispatcher) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return nil
}

func (d *stayDispatcher) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, nType, _, _ string, payload models.NotificationPayload) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.sent == nil {
		d.sent = map[string][]uuid.UUID{}
	}
	template := nType
	if payload.Copy != nil {
		template = payload.Copy.Template
	}
	d.sent[template] = append(d.sent[template], users...)
	return nil
}

// Three days before the last day, in the household's morning, the member and
// the housemates they would settle with are reminded once to settle up;
// someone with an even balance hears nothing.
func TestMemberStay_RemindsToSettleUp(t *testing.T) {
	w := newChoreTurnsWorld(t)
	w.aliceLendsBob(t)
	w.leavesOn(t, w.bob, "2027-01-10")
	// alice paid carol back her share: carol is even.
	_, err := testDB.Exec(context.Background(), `INSERT INTO settlements (group_id, from_user_id, to_user_id, amount, status, created_by)
		VALUES ($1, $2, $3, 1000, 'confirmed', $2)`, w.group.ID, w.carol.ID, w.alice.ID)
	require.NoError(t, err)
	w.leavesOn(t, w.carol, "2027-01-10")
	d := &stayDispatcher{}
	job := jobs.NewMemberStays(testDB, d, logger.New("test"))

	job.RunAt(time.Date(2027, time.January, 6, 10, 0, 0, 0, time.UTC))
	job.RunAt(time.Date(2027, time.January, 7, 7, 0, 0, 0, time.UTC))
	assert.Empty(t, d.sent, "reminded too early, or in the night")

	job.RunAt(time.Date(2027, time.January, 7, 10, 0, 0, 0, time.UTC))
	job.RunAt(time.Date(2027, time.January, 8, 10, 0, 0, 0, time.UTC))
	assert.Equal(t, []uuid.UUID{w.bob.ID}, d.sent[models.NotificationTemplateStayEndingYou])
	assert.Equal(t, []uuid.UUID{w.alice.ID}, d.sent[models.NotificationTemplateStayEndingHousemate])
}

// A housemate who has moved out is not a housemate: the reminder that
// someone is leaving soon reaches only people who still live there, even
// when the one who left is owed money.
func TestMemberStay_ReminderSkipsSomeoneWhoMovedOut(t *testing.T) {
	w := newChoreTurnsWorld(t)
	w.aliceLendsBob(t)
	_, err := testDB.Exec(context.Background(),
		`UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, w.group.ID, w.alice.ID)
	require.NoError(t, err)
	w.leavesOn(t, w.bob, "2027-01-10")
	d := &stayDispatcher{}

	jobs.NewMemberStays(testDB, d, logger.New("test")).RunAt(time.Date(2027, time.January, 8, 10, 0, 0, 0, time.UTC))

	assert.NotContains(t, d.sent[models.NotificationTemplateStayEndingHousemate], w.alice.ID,
		"a former member was told to settle up with someone leaving the household they left")
}

// failingStayDispatcher cannot write the inbox: the database is down.
type failingStayDispatcher struct{ stayDispatcher }

func (d *failingStayDispatcher) DispatchToUsers(context.Context, []uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	return errors.New("inbox unavailable")
}

// A reminder that could not be sent is tried again on the next run, not
// counted as sent.
func TestMemberStay_ReminderThatFailedIsTriedAgain(t *testing.T) {
	w := newChoreTurnsWorld(t)
	w.aliceLendsBob(t)
	w.leavesOn(t, w.bob, "2027-01-10")

	jobs.NewMemberStays(testDB, &failingStayDispatcher{}, logger.New("test")).RunAt(time.Date(2027, time.January, 8, 10, 0, 0, 0, time.UTC))
	d := &stayDispatcher{}
	jobs.NewMemberStays(testDB, d, logger.New("test")).RunAt(time.Date(2027, time.January, 8, 11, 0, 0, 0, time.UTC))

	assert.Equal(t, []uuid.UUID{w.bob.ID}, d.sent[models.NotificationTemplateStayEndingYou],
		"a reminder whose send failed was never tried again")
	assert.Equal(t, []uuid.UUID{w.alice.ID}, d.sent[models.NotificationTemplateStayEndingHousemate])
}
