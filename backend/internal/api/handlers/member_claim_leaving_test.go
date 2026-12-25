package handlers

import (
	"context"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// Carol says she was the lost guest alice, and leaves before anyone answers.
// Her claim could no longer be answered, and kept alice from being claimed by
// whoever she really was for two weeks. It ends as she leaves.
func TestThatWasMe_LeavingEndsTheClaim(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.remove(t, w.bobTok, w.carol).code)
	assert.Equal(t, models.ClaimWithdrawn, w.outcome(t, w.alice))
	require.Equal(t, http.StatusCreated, w.claim(t, w.bobTok, w.alice).code)

	// And the other way round: the guest leaves.
	require.Equal(t, http.StatusNoContent, w.remove(t, w.aliceTok, w.alice).code)
	assert.Equal(t, models.ClaimLapsed, w.outcome(t, w.alice))
}

// A guest who had claimed another lost guest turns out to be carol: the claim
// is hers now.
func TestThatWasMe_AClaimFollowsItsClaimer(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.bob, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.aliceTok, w.bob).code)
	dave := createTestUser(t, "dave-claims@example.com", "Password123!")
	execSQL(t, `INSERT INTO group_memberships (id, group_id, user_id, role) VALUES ($1, $2, $3, 'member')`, uuid.New(), w.group.ID, dave.ID)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, generateTestToken(dave.ID), w.alice).code)

	var claimer uuid.UUID
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT claimer_id FROM member_claims WHERE guest_id = $1 AND ended_at IS NULL`, w.bob.ID).Scan(&claimer))
	assert.Equal(t, w.carol.ID, claimer)
	require.Equal(t, http.StatusNoContent, w.confirm(t, generateTestToken(dave.ID), w.bob).code)
}

// A calendar the lost phone shared with the household is no longer shared
// once its guest is merged, as when someone leaves.
func TestThatWasMe_TheGuestsCalendarsAreNoLongerShared(t *testing.T) {
	w := newClaimWorld(t)
	conn, cal := uuid.New(), uuid.New()
	execSQL(t, `INSERT INTO calendar_connections (id, user_id, kind, name, device_id) VALUES ($1, $2, 'device', 'phone', 'lost')`, conn, w.alice.ID)
	execSQL(t, `INSERT INTO external_calendars (id, connection_id, user_id, external_id, name) VALUES ($1, $2, $3, 'own', 'own')`, cal, conn, w.alice.ID)
	execSQL(t, `INSERT INTO external_calendar_shares (calendar_id, group_id, visibility) VALUES ($1, $2, 'details')`, cal, w.group.ID)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)
	var shares int
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT count(*) FROM external_calendar_shares WHERE calendar_id = $1`, cal).Scan(&shares))
	assert.Zero(t, shares)
}

// A claim still waiting for a housemate's answer is no news: the job looks at
// it every ten minutes and told every open app each time, which read the
// household anew for two weeks.
func TestThatWasMe_AWaitingClaimTellsNobodyAgain(t *testing.T) {
	w := newClaimWorld(t)
	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	w.age(t, w.alice, "2 days")
	hub := sse.New()
	var told atomic.Int32
	hub.OnPublish(func(sse.Event) { told.Add(1) })
	w.svc.SetHub(hub)
	_, err := w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.Zero(t, told.Load())

	w.age(t, w.alice, "15 days")
	_, err = w.svc.SettleDue(context.Background())
	require.NoError(t, err)
	assert.EqualValues(t, 1, told.Load(), "the claim lapsed")
}

// A chore saved while the merge goes through keeps the guest's place in its
// rotation for who they are now: it named someone gone, and the claimer never
// got a turn of it again.
func TestThatWasMe_AChoreSavedMeanwhileRotatesThroughTheClaimer(t *testing.T) {
	w := newClaimWorld(t)
	ctx := context.Background()
	chores := newTestChoreRepo()
	chore := &models.Chore{GroupID: w.group.ID, Name: "Dishes", RotationType: "schedule", Frequency: "weekly", PeriodInterval: 1,
		AssignmentType: "round_robin", IsActive: true, AssignmentConfig: []uuid.UUID{w.alice.ID, w.bob.ID}}
	require.NoError(t, chores.CreateChore(ctx, chore))
	stale, err := chores.GetChoreByID(ctx, chore.ID)
	require.NoError(t, err)

	w.setGuest(t, w.alice, 3*time.Hour)
	require.Equal(t, http.StatusCreated, w.claim(t, w.carolTok, w.alice).code)
	require.Equal(t, http.StatusNoContent, w.confirm(t, w.bobTok, w.alice).code)

	require.NoError(t, chores.UpdateChore(ctx, stale))
	saved, err := chores.GetChoreByID(ctx, chore.ID)
	require.NoError(t, err)
	assert.Equal(t, []uuid.UUID{w.carol.ID, w.bob.ID}, saved.AssignmentConfig)
	assert.Equal(t, saved.AssignmentConfig, stale.AssignmentConfig)
}
