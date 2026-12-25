package jobs

import (
	"context"
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type fakeActivityDigestRepo struct {
	batches []activityNotificationBatch
	deleted []uuid.UUID
	// deferred is when each released batch is next due.
	deferred map[uuid.UUID]time.Time
	// settlements are the payments that exist, by id.
	settlements map[uuid.UUID]models.SettlementStatus
	// expenses and dinners are what still stands, by id.
	expenses map[uuid.UUID]digestExpense
	dinners  map[uuid.UUID]digestDinner
	// gone are the people who no longer live there.
	gone map[uuid.UUID]bool
}

func (r *fakeActivityDigestRepo) LivesThere(_ context.Context, _, id uuid.UUID) (bool, error) {
	return !r.gone[id], nil
}

func (r *fakeActivityDigestRepo) Expenses(_ context.Context, ids []uuid.UUID) (out []digestExpense, _ error) {
	for _, id := range ids {
		if e, ok := r.expenses[id]; ok {
			e.ID = id
			out = append(out, e)
		}
	}
	return out, nil
}

func (r *fakeActivityDigestRepo) Dinners(_ context.Context, _ uuid.UUID, ids []uuid.UUID) (out []digestDinner, _ error) {
	for _, id := range ids {
		if d, ok := r.dinners[id]; ok {
			out = append(out, d)
		}
	}
	return out, nil
}

func (r *fakeActivityDigestRepo) SettlementStatus(_ context.Context, id uuid.UUID) (models.SettlementStatus, bool, error) {
	status, ok := r.settlements[id]
	return status, ok, nil
}

func (r *fakeActivityDigestRepo) DeferActivityNotificationBatch(_ context.Context, id uuid.UUID, _, until time.Time) error {
	if r.deferred == nil {
		r.deferred = map[uuid.UUID]time.Time{}
	}
	r.deferred[id] = until
	return nil
}

func (r *fakeActivityDigestRepo) ClaimDueActivityNotificationBatches(context.Context, time.Time, int) ([]activityNotificationBatch, error) {
	return r.batches, nil
}

func (r *fakeActivityDigestRepo) DeleteClaimedActivityNotificationBatch(_ context.Context, id uuid.UUID, _ time.Time) error {
	r.deleted = append(r.deleted, id)
	return nil
}

type capturedImmediateDispatch struct {
	groupID uuid.UUID
	actorID uuid.UUID
	nType   string
	title   string
	body    string
	payload models.NotificationPayload
	calls   int
	err     error
}

func (d *capturedImmediateDispatch) DispatchToGroupNow(_ context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	d.calls++
	d.groupID, d.actorID, d.nType, d.title, d.body, d.payload = groupID, actorID, nType, title, body, payload
	return d.err
}

func mealPlanPayloadJSON(t *testing.T, id uuid.UUID) json.RawMessage {
	t.Helper()
	data, err := json.Marshal(models.NotificationPayload{
		Screen: models.ScreenMealPlan, EntityType: models.EntityTypeMealPlan,
		ID: id.String(), ActorName: "Mina", EntityName: "Meal plan", ItemName: "Tacos",
		Copy: models.NewNotificationCopy(models.NotificationTemplateMealPlanChanged, map[string]string{
			"actor_name": "Mina", "group_name": "Flatmates",
		}),
	})
	require.NoError(t, err)
	return data
}

func TestActivityNotificationDigest_Run(t *testing.T) {
	groupID, actorID, mealPlanID := uuid.New(), uuid.New(), uuid.New()

	t.Run("replays a single event exactly as it would have been sent", func(t *testing.T) {
		batchID := uuid.New()
		repo := &fakeActivityDigestRepo{batches: []activityNotificationBatch{{
			ID: batchID, GroupID: groupID, ActorID: actorID, Type: models.NotificationTypeMealPlanChanged,
			ActorName: "Mina", LastItemName: "Tacos", ItemNames: []string{"Tacos"}, ItemCount: 1,
			Title: "Meal plan updated", Body: "Mina updated the meal plan in Flatmates.",
			Payload: mealPlanPayloadJSON(t, mealPlanID), GroupName: "Flatmates", UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedImmediateDispatch{}
		job := &ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		assert.Equal(t, 1, dispatcher.calls)
		assert.Equal(t, groupID, dispatcher.groupID)
		assert.Equal(t, actorID, dispatcher.actorID)
		assert.Equal(t, models.NotificationTypeMealPlanChanged, dispatcher.nType)
		assert.Equal(t, "Meal plan updated", dispatcher.title)
		assert.Equal(t, "Mina updated the meal plan in Flatmates.", dispatcher.body)
		assert.Equal(t, mealPlanID.String(), dispatcher.payload.ID)
		assert.Equal(t, groupID.String(), dispatcher.payload.GroupID)
		require.NotNil(t, dispatcher.payload.Copy)
		assert.Equal(t, models.NotificationTemplateMealPlanChanged, dispatcher.payload.Copy.Template)
		assert.Equal(t, []uuid.UUID{batchID}, repo.deleted)
	})

	t.Run("summarizes a burst of meal plan edits with the recipes", func(t *testing.T) {
		repo := &fakeActivityDigestRepo{batches: []activityNotificationBatch{{
			ID: uuid.New(), GroupID: groupID, ActorID: actorID, Type: models.NotificationTypeMealPlanChanged,
			ActorName: "Mina", LastItemName: "Tacos", ItemNames: []string{"Pasta", "Curry", "Tacos"}, ItemCount: 5,
			Title: "Meal plan updated", Body: "Mina updated the meal plan in Flatmates.",
			Payload: mealPlanPayloadJSON(t, mealPlanID), GroupName: "Flatmates", UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedImmediateDispatch{}
		job := &ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		assert.Equal(t, models.NotificationTypeMealPlanChanged, dispatcher.nType)
		assert.Equal(t, "Meal plan updated", dispatcher.title)
		assert.Equal(t, "Mina made 5 changes to the meal plan in Flatmates: Pasta, Curry, Tacos, …", dispatcher.body)
		assert.Equal(t, models.ScreenMealPlan, dispatcher.payload.Screen)
		assert.Equal(t, mealPlanID.String(), dispatcher.payload.ID)
		require.NotNil(t, dispatcher.payload.Copy)
		assert.Equal(t, models.NotificationTemplateMealPlanChangedDigest, dispatcher.payload.Copy.Template)
		assert.Equal(t, "5", dispatcher.payload.Copy.Params["change_count"])
		assert.Equal(t, "Pasta, Curry, Tacos, …", dispatcher.payload.Copy.Params["item_names"])
		assert.Equal(t, "Flatmates", dispatcher.payload.Copy.Params["group_name"])
	})

	t.Run("summarizes a run of expenses with each reader's share", func(t *testing.T) {
		groceries, petrol, expenseID, reader := uuid.New(), uuid.New(), uuid.New(), uuid.New()
		payload, err := json.Marshal(map[string]any{
			"screen": models.ScreenExpenseDetail, "entity_type": models.EntityTypeExpense,
			"id": expenseID, "ids": []uuid.UUID{groceries, petrol, expenseID}, "actor_name": "Mina", "entity_name": "Pizza",
		})
		require.NoError(t, err)
		expense := func(name string, amount int64, payer uuid.UUID) digestExpense {
			return digestExpense{Name: name, Amount: amount, Currency: "EUR", Payer: payer, PaidBy: "Mina",
				Shares: map[uuid.UUID]int64{actorID: amount / 2, reader: amount / 2}}
		}
		repo := &fakeActivityDigestRepo{expenses: map[uuid.UUID]digestExpense{
			groceries: expense("Groceries", 4000, actorID), petrol: expense("Petrol", 6000, reader), expenseID: expense("Pizza", 2400, actorID),
		}, batches: []activityNotificationBatch{{
			ID: uuid.New(), GroupID: groupID, ActorID: actorID, Type: models.NotificationTypeExpenseCreated,
			ActorName: "Mina", LastItemName: "Pizza", ItemNames: []string{"Groceries", "Petrol", "Pizza"}, ItemCount: 3,
			Title: "Expense added", Body: "Mina added Pizza in Flatmates.",
			Payload: payload, GroupName: "Flatmates", UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedImmediateDispatch{}
		job := &ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		assert.Equal(t, models.NotificationTypeExpenseCreated, dispatcher.nType)
		assert.Equal(t, "Expenses added", dispatcher.title)
		assert.Equal(t, "Mina added 3 expenses in Flatmates: Groceries, Petrol, Pizza", dispatcher.body)
		assert.Equal(t, models.ScreenExpenseDetail, dispatcher.payload.Screen)
		assert.Equal(t, expenseID.String(), dispatcher.payload.ID)
		require.NotNil(t, dispatcher.payload.Copy)
		assert.Equal(t, models.NotificationTemplateExpensesCreatedDigest, dispatcher.payload.Copy.Template)
		assert.Equal(t, "3", dispatcher.payload.Copy.Params["expense_count"])
		assert.Equal(t, "Groceries, Petrol, Pizza", dispatcher.payload.Copy.Params["expense_names"])
		assert.Equal(t, "3200", dispatcher.payload.Each[reader]["share_minor"], "what they paid themselves is no share")
		assert.Equal(t, "EUR", dispatcher.payload.Each[reader]["currency"])
	})

	t.Run("keeps a claimed batch when dispatch fails", func(t *testing.T) {
		repo := &fakeActivityDigestRepo{batches: []activityNotificationBatch{{
			ID: uuid.New(), GroupID: groupID, ActorID: actorID, Type: models.NotificationTypeMealPlanChanged,
			ActorName: "Mina", ItemCount: 2, Title: "Meal plan updated", Body: "b",
			Payload: mealPlanPayloadJSON(t, mealPlanID), GroupName: "Flatmates", UpdatedAt: time.Now(),
		}}}
		dispatcher := &capturedImmediateDispatch{err: errors.New("delivery failed")}
		job := &ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

		job.RunAt(middayUTC)

		require.Empty(t, repo.deleted)
		assert.Equal(t, 1, dispatcher.calls)
	})
}

// Jonas added an expense and deleted it a minute later; Mara still read
// "Expense added" when the digest went out.
func TestActivityNotificationDigest_DeletedExpenseIsNotAnnounced(t *testing.T) {
	gone, kept := uuid.New(), uuid.New()
	batch := func(expense uuid.UUID) activityNotificationBatch {
		payload, err := json.Marshal(models.NotificationPayload{
			Screen: models.ScreenExpenseDetail, EntityType: models.EntityTypeExpense, ID: expense.String(),
		})
		require.NoError(t, err)
		return activityNotificationBatch{
			ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), Type: models.NotificationTypeExpenseCreated,
			ActorName: "Jonas", ItemCount: 1, Title: "Expense added", Body: "Jonas added it", Payload: payload,
			GroupName: "Flat", UpdatedAt: time.Now(), TimeZone: "UTC",
		}
	}
	repo := &fakeActivityDigestRepo{
		batches:  []activityNotificationBatch{batch(gone), batch(kept)},
		expenses: map[uuid.UUID]digestExpense{kept: {Name: "Pizza", Amount: 2400, Currency: "EUR"}},
	}
	dispatcher := &capturedImmediateDispatch{}
	job := &ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}

	job.RunAt(time.Date(2027, time.March, 3, 12, 0, 0, 0, time.UTC))

	assert.Equal(t, 1, dispatcher.calls)
	assert.Equal(t, kept.String(), dispatcher.payload.ID)
	assert.Len(t, repo.deleted, 2)
}

func TestActivityNotificationDigest_WaitsOutTheNight(t *testing.T) {
	batchID := uuid.New()
	repo := &fakeActivityDigestRepo{batches: []activityNotificationBatch{{
		ID: batchID, GroupID: uuid.New(), ActorID: uuid.New(), Type: models.NotificationTypeExpenseCreated,
		ActorName: "Sam", ItemCount: 1, Title: "Expense added", Body: "Sam added Pizza",
		GroupName: "Flat", UpdatedAt: time.Now(), TimeZone: "America/New_York",
	}}}
	dispatcher := &capturedImmediateDispatch{}
	job := &ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}
	ny, _ := time.LoadLocation("America/New_York")

	job.RunAt(time.Date(2027, time.March, 3, 1, 30, 0, 0, ny))

	assert.Empty(t, dispatcher.nType)
	assert.True(t, repo.deferred[batchID].Equal(time.Date(2027, time.March, 3, 7, 0, 0, 0, ny)))
}

// One expense says who paid how much and what it means to the reader: their
// share, or what they get back.
func TestActivityNotificationDigest_AnExpenseSaysYourShare(t *testing.T) {
	expenseID, payer, reader, apart := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	payload, err := json.Marshal(models.NotificationPayload{
		Screen: models.ScreenExpenseDetail, EntityType: models.EntityTypeExpense, ID: expenseID.String(),
	})
	require.NoError(t, err)
	repo := &fakeActivityDigestRepo{
		expenses: map[uuid.UUID]digestExpense{expenseID: {Name: "Pizza", Amount: 2400, Currency: "EUR", Payer: payer, PaidBy: "Jonas",
			Shares: map[uuid.UUID]int64{payer: 800, reader: 1600}}},
		batches: []activityNotificationBatch{{
			ID: uuid.New(), GroupID: uuid.New(), ActorID: payer, Type: models.NotificationTypeExpenseCreated,
			ActorName: "Jonas", ItemCount: 1, Payload: payload, GroupName: "Flat", UpdatedAt: time.Now(), TimeZone: "UTC",
		}},
	}
	dispatcher := &capturedImmediateDispatch{}
	(&ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}).RunAt(middayUTC)

	assert.Equal(t, map[string]string{"amount_minor": "2400", "currency": "EUR", "payer_name": "Jonas", "share_minor": "1600"}, dispatcher.payload.Each[reader])
	assert.Equal(t, map[string]string{"amount_minor": "2400", "currency": "EUR", "owed_minor": "1600"}, dispatcher.payload.Each[payer])
	assert.Empty(t, dispatcher.payload.Each[apart])
}

// A burst of planning says which dinner is on which day, as the plan stands
// when the news goes out, and a day further off than a week has no weekday.
func TestActivityNotificationDigest_DinnersSayTheirDay(t *testing.T) {
	moved, far, gone := uuid.New(), uuid.New(), uuid.New()
	payload, err := json.Marshal(map[string]any{
		"screen": models.ScreenMealPlan, "id": gone, "ids": []uuid.UUID{moved, far, gone, moved},
		"copy": models.NewNotificationCopy(models.NotificationTemplateMealPlanChanged, map[string]string{"actor_name": "Mina", "group_name": "Flat"}),
	})
	require.NoError(t, err)
	day := time.Date(middayUTC.Year(), middayUTC.Month(), middayUTC.Day(), 0, 0, 0, 0, time.UTC)
	repo := &fakeActivityDigestRepo{
		dinners: map[uuid.UUID]digestDinner{moved: {Name: "Tacos", Date: day.AddDate(0, 0, 2)}, far: {Name: "Curry", Date: day.AddDate(0, 0, 9)}},
		batches: []activityNotificationBatch{{
			ID: uuid.New(), GroupID: uuid.New(), ActorID: uuid.New(), Type: models.NotificationTypeMealPlanChanged,
			ActorName: "Mina", ItemCount: 4, Payload: payload, GroupName: "Flat", UpdatedAt: time.Now(), TimeZone: "UTC",
		}},
	}
	dispatcher := &capturedImmediateDispatch{}
	(&ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}).RunAt(middayUTC)

	assert.JSONEq(t, `[{"name":"Tacos","date":"`+day.AddDate(0, 0, 2).Format(time.DateOnly)+`"},{"name":"Curry"}]`, dispatcher.payload.Copy.Params["meals"])
}

// Someone who joined in the night and left again by the morning is no news.
func TestActivityNotificationDigest_WhoLeftAgainIsNotAnnounced(t *testing.T) {
	stays, left := uuid.New(), uuid.New()
	batch := func(who uuid.UUID) activityNotificationBatch {
		payload, err := json.Marshal(models.NotificationPayload{Screen: models.ScreenHouseholdHub, EntityType: models.EntityTypeMember, ID: who.String()})
		require.NoError(t, err)
		return activityNotificationBatch{ID: uuid.New(), GroupID: uuid.New(), ActorID: who, Type: models.NotificationTypeMemberJoined,
			ActorName: "Jonas", ItemCount: 1, Payload: payload, GroupName: "Flat", UpdatedAt: time.Now(), TimeZone: "UTC"}
	}
	repo := &fakeActivityDigestRepo{gone: map[uuid.UUID]bool{left: true}, batches: []activityNotificationBatch{batch(left), batch(stays)}}
	dispatcher := &capturedImmediateDispatch{}
	(&ActivityNotificationDigest{repo: repo, dispatcher: dispatcher, log: logger.New("test")}).RunAt(middayUTC)

	assert.Equal(t, 1, dispatcher.calls)
	assert.Equal(t, stays.String(), dispatcher.payload.ID)
}
