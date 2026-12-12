package jobs

import (
	"encoding/json"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// receivedEvent is one event an open app received, its payload decoded.
type receivedEvent struct {
	Type    string
	Payload map[string]string
}

// drainEvents reads what the hub delivered to ch until it has been quiet
// for a moment.
func drainEvents(t *testing.T, ch chan []byte) []receivedEvent {
	t.Helper()
	var got []receivedEvent
	for {
		select {
		case raw := <-ch:
			var event sse.Event
			require.NoError(t, json.Unmarshal(raw, &event))
			var payload map[string]string
			require.NoError(t, json.Unmarshal(event.Payload, &payload))
			got = append(got, receivedEvent{Type: event.Type, Payload: payload})
		case <-time.After(200 * time.Millisecond):
			return got
		}
	}
}

func dueDailyRule(groupID uuid.UUID, nextDue time.Time) models.RecurringExpense {
	return models.RecurringExpense{
		ID:          uuid.New(),
		GroupID:     groupID,
		PayerID:     uuid.New(),
		Amount:      1200,
		Description: "Cleaner",
		Currency:    "EUR",
		Frequency:   "daily",
		NextDue:     nextDue,
		IsActive:    true,
		SplitMode:   "payer_only",
	}
}

// A charge the job writes must reach the Money screen and the widgets of
// everyone who has the app open, as a charge someone adds does.
func TestRecurringExpenseJob_TellsOpenAppsAboutEachCharge(t *testing.T) {
	groupID := uuid.New()
	hub := sse.New()
	ch := hub.Subscribe(groupID.String(), "")
	defer hub.Unsubscribe(groupID.String(), ch)

	// Two days have fallen due since the job last ran.
	re := dueDailyRule(groupID, time.Now().UTC().Add(-36*time.Hour))
	repo := new(mockRecurringExpenseRepo)
	repo.On("ListDueRecurringExpenses", mock.Anything, mock.Anything).
		Return([]dueRecurringExpense{{RecurringExpense: re}}, nil)
	var written []string
	repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything,
		re.ID, mock.Anything, mock.Anything, mock.Anything).
		Run(func(args mock.Arguments) {
			written = append(written, args.Get(1).(*models.Expense).ID.String())
		}).Return(nil)
	push := new(mockPusher)
	push.On("BroadcastToGroup", groupID, mock.AnythingOfType("string")).Return(nil)

	job := newRecurringExpenseJob(repo, push, logger.New("test"))
	job.SetHub(hub)
	job.Run()

	require.Len(t, written, 2)
	require.Equal(t, []receivedEvent{
		{Type: "expense:created", Payload: map[string]string{"expense_id": written[0]}},
		{Type: "expense:created", Payload: map[string]string{"expense_id": written[1]}},
		{Type: "recurring_expense:updated", Payload: map[string]string{"recurring_expense_id": re.ID.String()}},
	}, drainEvents(t, ch))
}

// A rule the job pauses changes on every open Money screen: it shows as
// paused there without a refresh.
func TestRecurringExpenseJob_TellsOpenAppsAboutAPause(t *testing.T) {
	groupID := uuid.New()
	hub := sse.New()
	ch := hub.Subscribe(groupID.String(), "")
	defer hub.Unsubscribe(groupID.String(), ch)

	re := dueDailyRule(groupID, time.Now().UTC().Add(-24*time.Hour))
	repo := new(mockRecurringExpenseRepo)
	repo.On("ListDueRecurringExpenses", mock.Anything, mock.Anything).
		Return([]dueRecurringExpense{{RecurringExpense: re}}, nil)
	repo.On("ProcessRecurringExpense", mock.Anything, mock.Anything, mock.Anything,
		re.ID, mock.Anything, mock.Anything, mock.Anything).Return(errRecurringPartyLeft)

	job := newRecurringExpenseJob(repo, new(mockPusher), logger.New("test"))
	job.SetHub(hub)
	job.Run()

	require.Equal(t, []receivedEvent{
		{Type: "recurring_expense:updated", Payload: map[string]string{"recurring_expense_id": re.ID.String()}},
	}, drainEvents(t, ch))
}
