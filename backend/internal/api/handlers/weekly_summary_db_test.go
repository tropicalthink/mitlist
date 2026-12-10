package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// The weekly summary counts this household's events of the last seven days,
// split into the reader's own and everyone's, against the seven days before;
// another household's activity never counts.
func TestWeeklySummary_CountsTheHouseholdsWeek(t *testing.T) {
	w := newRecipeVisWorld(t) // Alice and Bob in Flat 1, Alice alone in Flat 2
	ctx := context.Background()
	now := time.Now().UTC()
	ago := func(days float64) time.Time { return now.Add(-time.Duration(days * 24 * float64(time.Hour))) }
	exec := func(sql string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, sql, args...)
		require.NoError(t, err)
	}
	listItem := func(group uuid.UUID, by uuid.UUID, at time.Time) {
		t.Helper()
		list := uuid.New()
		exec(`INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')`, list, group)
		exec(`INSERT INTO list_items (list_id, name, quantity, unit, position, added_by, created_at, updated_at) VALUES ($1, 'oats', 1, 'pcs', 1, $2, $3, $3)`, list, by, at)
	}
	expense := func(by uuid.UUID, at time.Time) {
		t.Helper()
		exec(`INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at)
			VALUES ($1, $2, $3, 1000, 1000, 'shop', 'groceries', 'EUR', $4, $4, $4)`, uuid.New(), w.flat1.ID, by, at)
	}

	listItem(w.flat1.ID, w.alice.ID, ago(1))  // current, Alice
	listItem(w.flat1.ID, w.alice.ID, ago(10)) // previous, Alice
	listItem(w.flat2.ID, w.alice.ID, ago(1))  // another household
	expense(w.bob.ID, ago(2))                 // current, Bob
	expense(w.bob.ID, ago(20))                // outside both weeks

	chore := uuid.New()
	assignment := uuid.New()
	exec(`INSERT INTO chores (id, group_id, name, rotation_type, frequency, start_date) VALUES ($1, $2, 'Bins', 'round-robin', 'weekly', $3)`, chore, w.flat1.ID, ago(30))
	exec(`INSERT INTO chore_assignments (id, chore_id, user_id, status, due_date, assigned_at) VALUES ($1, $2, $3, 'completed', $4, $4)`, assignment, chore, w.alice.ID, ago(3))
	require.NoError(t, repositories.NewChoreRepository(testDB).CreateCompletion(ctx, &models.ChoreCompletion{AssignmentID: assignment, CompletedBy: w.alice.ID, CompletedAt: ago(3)}))

	soup := w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	exec(`INSERT INTO meal_plans (group_id, date, slot, recipe_id, created_at) VALUES ($1, $2, 'dinner', $3, $4)`, w.flat1.ID, ago(1), soup.ID, ago(1)) // nobody cooks

	svc := services.NewWeeklySummaryService(repositories.NewWeeklySummaryRepository(testDB), newTestGroupRepo())
	got, err := svc.GetWeeklySummary(ctx, w.alice, w.flat1.ID, "")
	require.NoError(t, err)

	counts := map[string]models.WeeklyCategoryCount{}
	for _, c := range got.Categories {
		counts[c.Category] = c
	}
	assert.Equal(t, models.WeeklyCategoryCount{Category: "lists", Count: 1, Previous: 1, Mine: 1}, counts["lists"])
	assert.Equal(t, models.WeeklyCategoryCount{Category: "expenses", Count: 1}, counts["expenses"])
	assert.Equal(t, models.WeeklyCategoryCount{Category: "chores", Count: 1, Mine: 1}, counts["chores"])
	assert.Equal(t, models.WeeklyCategoryCount{Category: "meals", Count: 1}, counts["meals"])
	// The recipe Alice wrote just now is this week's too.
	assert.Equal(t, models.WeeklyCategoryCount{Category: "recipes", Count: 1, Mine: 1}, counts["recipes"])
	assert.Equal(t, 5, got.Total)
	assert.Equal(t, 1, got.Previous)
	assert.Equal(t, 3, got.Mine)
	assert.Equal(t, 1, got.MinePrevious)
	assert.Equal(t, 2, got.ActiveMembers)
	assert.Equal(t, 2, got.MemberCount)
	days := 0
	for _, d := range got.Days {
		days += d.Count
	}
	assert.Equal(t, 5, days, "every event of this week falls on one of the last seven days")
}

// Events are counted on the calendar day of the zone asked for: 23:30 in
// Berlin on the 24th is the 24th, though a fixed +02:00 offset (Berlin's after
// the daylight-saving change on the 28th) put it on the 25th.
func TestWeeklySummaryRepo_BucketsDaysInZone(t *testing.T) {
	w := newRecipeVisWorld(t)
	ctx := context.Background()
	berlin, _ := time.LoadLocation("Europe/Berlin")
	at := time.Date(2027, time.March, 24, 23, 30, 0, 0, berlin)
	_, err := testDB.Exec(ctx, `INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at)
		VALUES ($1, $2, $3, 1000, 1000, 'shop', 'groceries', 'EUR', $4, $4, $4)`, uuid.New(), w.flat1.ID, w.bob.ID, at)
	require.NoError(t, err)

	end := time.Date(2027, time.March, 30, 12, 0, 0, 0, berlin)
	buckets, _, err := repositories.NewWeeklySummaryRepository(testDB).CountWeeklyEvents(ctx, w.flat1.ID, end.AddDate(0, 0, -14), end.AddDate(0, 0, -7), end, "Europe/Berlin")
	require.NoError(t, err)
	require.Len(t, buckets, 1)
	assert.Equal(t, "2027-03-24", buckets[0].Day.Format("2006-01-02"))
}
