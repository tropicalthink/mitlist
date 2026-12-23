package jobs

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// D-62: a repeating expense splits among whoever lives there when it runs.

func recordWrites(repo *mockRecurringExpenseRepo) *[][]models.Split {
	var written [][]models.Split
	repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything, mock.Anything).
		Run(func(args mock.Arguments) { written = append(written, args.Get(2).([]models.Split)) }).
		Return(nil)
	return &written
}

func splitBy(splits []models.Split) map[uuid.UUID]int64 {
	out := map[uuid.UUID]int64{}
	for _, s := range splits {
		out[s.UserID] = s.Amount
	}
	return out
}

func sum(splits []models.Split) (total int64) {
	for _, s := range splits {
		total += s.Amount
	}
	return total
}

// A house of forty with people moving out and in. The rent rule was made
// when 38 lived there, split between all of them. Three have moved out
// since, five have moved in, and the job has been down since New Year, so
// one run writes January, February and March. Nobody gone is charged, and
// nobody pays for a month before they moved in.
func TestRecurringExpenseJob_EveryoneRuleSplitsAmongWhoeverLivesThere(t *testing.T) {
	at := func(y int, m time.Month, d, h int) time.Time { return time.Date(y, m, d, h, 0, 0, 0, time.UTC) }
	var original []uuid.UUID
	for i := 0; i < 38; i++ {
		original = append(original, uuid.New())
	}
	movedOut := original[35:]
	var members []householdMember
	for _, id := range original[:35] {
		members = append(members, householdMember{UserID: id, JoinedAt: at(2026, time.June, 1, 12)})
	}
	december1, december2 := uuid.New(), uuid.New()
	january := uuid.New()
	march1, march2 := uuid.New(), uuid.New() // after March's bill that morning
	members = append(members,
		householdMember{UserID: december1, JoinedAt: at(2026, time.December, 15, 12)},
		householdMember{UserID: december2, JoinedAt: at(2026, time.December, 20, 12)},
		householdMember{UserID: january, JoinedAt: at(2027, time.January, 20, 12)},
		householdMember{UserID: march1, JoinedAt: at(2027, time.March, 1, 10)},
		householdMember{UserID: march2, JoinedAt: at(2027, time.March, 1, 11)},
	)
	require.Len(t, members, 40)

	var inputs []models.RecurringSplitInput
	for _, id := range original {
		inputs = append(inputs, models.RecurringSplitInput{UserID: id})
	}
	repo := &mockRecurringExpenseRepo{members: members}
	written := recordWrites(repo)
	job := &RecurringExpenseJob{repo: repo, log: logger.New("test")}
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: original[0], Amount: 120000,
		Description: "Rent", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: at(2027, time.January, 1, 0), SplitMode: "equal", SplitInputs: inputs,
		SplitEveryone: true,
	}, TimeZone: "UTC"}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, at(2027, time.March, 1, 12)))

	require.Len(t, *written, 3, "January, February and March")
	for i, month := range []struct {
		people int
		in     []uuid.UUID
		out    []uuid.UUID
	}{
		{37, []uuid.UUID{december1, december2}, []uuid.UUID{january, march1, march2}},
		{38, []uuid.UUID{december1, january}, []uuid.UUID{march1, march2}},
		{38, []uuid.UUID{january}, []uuid.UUID{march1, march2}},
	} {
		splits := (*written)[i]
		parts := splitBy(splits)
		assert.Len(t, parts, month.people, "month %d", i+1)
		assert.Equal(t, int64(120000), sum(splits), "month %d adds up", i+1)
		for _, id := range month.in {
			assert.Contains(t, parts, id, "month %d: moved in by then", i+1)
		}
		for _, id := range append(month.out, movedOut...) {
			assert.NotContains(t, parts, id, "month %d", i+1)
		}
		for _, s := range splits {
			assert.Equal(t, s.UserID == original[0], s.IsSettled, "only the payer's part is settled")
		}
	}
}

// A rule split between chosen people keeps to them: someone who moved out
// is dropped and the others keep their proportions; someone who moved in,
// or who was left out on purpose, stays out. The rule is written, not
// paused.
func TestRecurringExpenseJob_ChosenSplitDropsWhoLeftAndNobodyJoins(t *testing.T) {
	payer, sam, gone, newcomer := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	members := []householdMember{
		{UserID: payer, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)},
		{UserID: sam, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)},
		{UserID: newcomer, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)},
	}
	for _, c := range []struct {
		mode   string
		inputs []models.RecurringSplitInput
		want   map[uuid.UUID]int64
	}{
		{"shares", []models.RecurringSplitInput{{UserID: payer, Shares: 2}, {UserID: sam, Shares: 1}, {UserID: gone, Shares: 1}},
			map[uuid.UUID]int64{payer: 600, sam: 300}},
		{"percentage", []models.RecurringSplitInput{{UserID: payer, Percentage: 5000}, {UserID: sam, Percentage: 2500}, {UserID: gone, Percentage: 2500}},
			map[uuid.UUID]int64{payer: 600, sam: 300}},
		{"amount", []models.RecurringSplitInput{{UserID: payer, Amount: 450}, {UserID: sam, Amount: 225}, {UserID: gone, Amount: 225}},
			map[uuid.UUID]int64{payer: 600, sam: 300}},
		{"equal", []models.RecurringSplitInput{{UserID: payer}, {UserID: sam}, {UserID: gone}},
			map[uuid.UUID]int64{payer: 450, sam: 450}},
	} {
		t.Run(c.mode, func(t *testing.T) {
			repo := &mockRecurringExpenseRepo{members: members}
			written := recordWrites(repo)
			job := &RecurringExpenseJob{repo: repo, log: logger.New("test")}
			re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
				ID: uuid.New(), GroupID: uuid.New(), PayerID: payer, Amount: 900,
				Description: "Internet", Currency: "EUR", Frequency: "monthly", IsActive: true,
				NextDue: time.Now().Add(-24 * time.Hour), SplitMode: c.mode, SplitInputs: c.inputs,
			}}

			require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Now()))

			require.Len(t, *written, 1)
			assert.Equal(t, c.want, splitBy((*written)[0]))
		})
	}
}

type recipientRecorder struct {
	nType      []string
	recipients [][]uuid.UUID
}

func (r *recipientRecorder) DispatchToGroup(_ context.Context, _, _ uuid.UUID, nType, _, _ string, payload models.NotificationPayload) error {
	r.nType = append(r.nType, nType)
	r.recipients = append(r.recipients, payload.Recipients)
	return nil
}

func (r *recipientRecorder) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, nType, _, _ string, _ models.NotificationPayload) error {
	r.nType = append(r.nType, nType)
	r.recipients = append(r.recipients, users)
	return nil
}

// A repeating bill split between some of a big house is news to them only,
// as a one-off expense is (plans/064 scale: expense pushes go to the people
// in it): the internet two people share does not buzz the other forty.
func TestRecurringExpenseJob_ChargeIsNewsOnlyToThePeopleInIt(t *testing.T) {
	payer, sam := uuid.New(), uuid.New()
	members := []householdMember{
		{UserID: payer, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)},
		{UserID: sam, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)},
	}
	for i := 0; i < 40; i++ {
		members = append(members, householdMember{UserID: uuid.New(), JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)})
	}
	repo := &mockRecurringExpenseRepo{members: members}
	recordWrites(repo)
	rec := &recipientRecorder{}
	job := &RecurringExpenseJob{repo: repo, dispatcher: rec, log: logger.New("test")}
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: payer, Amount: 900,
		Description: "Internet", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: time.Date(2027, time.March, 9, 9, 0, 0, 0, time.UTC), SplitMode: "equal",
		SplitInputs: []models.RecurringSplitInput{{UserID: payer}, {UserID: sam}},
	}}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.March, 10, 9, 0, 0, 0, time.UTC)))

	require.Equal(t, []string{models.NotificationTypeRecurringExpenseCreated}, rec.nType)
	assert.ElementsMatch(t, []uuid.UUID{payer, sam}, rec.recipients[0], "the bill went to the whole house")
}

// The app sets a new repeating bill's first day to "tomorrow at this time",
// so one set up at half past ten at night is due at 22:30. It never
// reaches the household in its quiet hours: it waits for the next morning.
func TestRecurringExpenseJob_BillDueLateAtNightWaitsForTheMorning(t *testing.T) {
	amsterdam := time.FixedZone("CET", 3600)
	payer := uuid.New()
	repo := &mockRecurringExpenseRepo{members: []householdMember{{UserID: payer, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)}}}
	written := recordWrites(repo)
	job := &RecurringExpenseJob{repo: repo, log: logger.New("test")}
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: payer, Amount: 90000,
		Description: "Rent", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: time.Date(2027, time.March, 10, 22, 30, 0, 0, amsterdam), SplitMode: "payer_only",
	}, TimeZone: "Europe/Amsterdam"}

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.March, 10, 23, 0, 0, 0, amsterdam)))
	assert.Empty(t, *written, "a bill was written and pushed at 23:00")

	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.March, 11, 9, 0, 0, 0, amsterdam)))
	assert.Len(t, *written, 1, "the bill waits for the next morning, then comes")
}

// A bill due at half past nine in the evening falls to the run at 22:00, and
// one missed while the server was down to whenever it is back: in the
// household's night neither is written and pushed.
func TestRecurringExpenseJob_ARunAtNightWaitsForItsEnd(t *testing.T) {
	amsterdam := time.FixedZone("CET", 3600)
	payer := uuid.New()
	repo := &mockRecurringExpenseRepo{members: []householdMember{{UserID: payer, JoinedAt: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)}}}
	written := recordWrites(repo)
	told := &capturedDispatch{}
	job := &RecurringExpenseJob{repo: repo, dispatcher: told, log: logger.New("test")}
	re := dueRecurringExpense{RecurringExpense: models.RecurringExpense{
		ID: uuid.New(), GroupID: uuid.New(), PayerID: payer, Amount: 90000,
		Description: "Rent", Currency: "EUR", Frequency: "monthly", IsActive: true,
		NextDue: time.Date(2027, time.March, 10, 21, 30, 0, 0, amsterdam), SplitMode: "payer_only",
	}, TimeZone: "Europe/Amsterdam"}

	for _, night := range []time.Time{time.Date(2027, time.March, 10, 22, 0, 0, 0, amsterdam), time.Date(2027, time.March, 11, 6, 0, 0, 0, amsterdam)} {
		require.NoError(t, job.processRecurringExpense(context.Background(), re, night))
		assert.Empty(t, *written, night)
		assert.Empty(t, told.nType, night)
	}
	require.NoError(t, job.processRecurringExpense(context.Background(), re, time.Date(2027, time.March, 11, 7, 0, 0, 0, amsterdam)))
	require.Len(t, *written, 1)
	assert.Equal(t, models.NotificationTypeRecurringExpenseCreated, told.nType)
}
