package handlers

import (
	"context"
	"encoding/json"
	"fmt"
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
	"github.com/mitlist-app/mitlist/pkg/logger"
)

func newListFollowRouter() chi.Router {
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	NewListFollowHandler(repositories.NewListFollowRepository(testDB)).RegisterRoutes(r)
	return r
}

func createFollowTestList(t *testing.T, groupID uuid.UUID, name string) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	require.NoError(t, testDB.QueryRow(context.Background(),
		`INSERT INTO lists (group_id, name, type) VALUES ($1, $2, 'shopping') RETURNING id`, groupID, name).Scan(&id))
	return id
}

type followResponse struct {
	Notify       bool `json:"notify"`
	BigHousehold bool `json:"big_household"`
}

// A list's "Notify me": opening a list follows it, the member's own choice
// wins, and only members of the list's household can see or set it.
func TestListFollow_OpenedAndChosen(t *testing.T) {
	w := newRecipeVisWorld(t)
	router := newListFollowRouter()
	list := createFollowTestList(t, w.flat1.ID, "Groceries")
	other := createFollowTestList(t, w.flat2.ID, "Alice's flat")
	path := fmt.Sprintf("/lists/%s/notifications/", list)

	var got followResponse
	rec := execRequest(t, router, "POST", path+"opened", nil, w.bobTok)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
	assert.Equal(t, followResponse{Notify: true, BigHousehold: false}, got, "opening a list follows it; a flat of two is not big")

	rec = execRequest(t, router, "PUT", path+"follow", map[string]any{"notify": false}, w.bobTok)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
	assert.False(t, got.Notify)
	rec = execRequest(t, router, "POST", path+"opened", nil, w.bobTok)
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
	assert.False(t, got.Notify, "opening again keeps the choice")

	rec = execRequest(t, router, "POST", fmt.Sprintf("/lists/%s/notifications/opened", other), nil, w.bobTok)
	assert.Equal(t, http.StatusNotFound, rec.Code, "Bob is not in Flat 2")
	rec = execRequest(t, router, "PUT", fmt.Sprintf("/lists/%s/notifications/follow", other), map[string]any{"notify": true}, w.bobTok)
	assert.Equal(t, http.StatusNotFound, rec.Code)
}

type followDigestRecorder struct {
	users [][]uuid.UUID
	group int
}

func (d *followDigestRecorder) DispatchToGroup(context.Context, uuid.UUID, uuid.UUID, string, string, string, models.NotificationPayload) error {
	d.group++
	return nil
}

func (d *followDigestRecorder) DispatchToUsers(_ context.Context, users []uuid.UUID, _ uuid.UUID, _, _, _ string, _ models.NotificationPayload) error {
	d.users = append(d.users, users)
	return nil
}

// In a household of ten, Alice's additions to Groceries reach the members
// who follow it: Bob, who opened it; not Carol, who turned it off, nor the
// seven who never opened it. Adding to a list follows it.
func TestListFollow_BigHouseDigestReachesFollowers(t *testing.T) {
	w := newRecipeVisWorld(t)
	ctx := context.Background()
	carol := createTestUser(t, "carol-follow@example.com", "password123!")
	addTestMembership(t, w.flat1.ID, carol.ID, "member")
	for i := 0; i < 7; i++ {
		u := createTestUser(t, fmt.Sprintf("member%d-follow@example.com", i), "password123!")
		addTestMembership(t, w.flat1.ID, u.ID, "member")
	}
	list := createFollowTestList(t, w.flat1.ID, "Groceries")
	follows := repositories.NewListFollowRepository(testDB)
	_, err := follows.RecordOpened(ctx, list, w.bob.ID)
	require.NoError(t, err)
	_, err = follows.RecordOpened(ctx, list, carol.ID)
	require.NoError(t, err)
	_, err = follows.SetNotify(ctx, list, carol.ID, false)
	require.NoError(t, err)

	notifications := repositories.NewNotificationRepository(testDB)
	require.NoError(t, notifications.QueueListItemNotification(ctx, w.flat1.ID, w.alice.ID, list, "Alice", "Groceries", []string{"Milk"}))
	require.NoError(t, notifications.FlushListNotificationBatches(ctx, w.alice.ID, list))

	rec := &followDigestRecorder{}
	noon := time.Now().UTC().AddDate(0, 0, 1).Truncate(24 * time.Hour).Add(12 * time.Hour)
	newsSaved(t)
	jobs.NewListNotificationDigest(testDB, rec, logger.New("test")).RunAt(noon)

	assert.Zero(t, rec.group, "a big household's digest is not sent to everyone")
	require.Len(t, rec.users, 1)
	assert.Equal(t, []uuid.UUID{w.bob.ID}, rec.users[0])
	var aliceFollows bool
	require.NoError(t, testDB.QueryRow(ctx, `
		SELECT opened_at IS NOT NULL AND notify IS NULL FROM list_notification_follows WHERE list_id = $1 AND user_id = $2`,
		list, w.alice.ID).Scan(&aliceFollows))
	assert.True(t, aliceFollows, "adding to a list follows it")

	var got followResponse
	resp := execRequest(t, newListFollowRouter(), "POST", fmt.Sprintf("/lists/%s/notifications/opened", list), nil, generateTestToken(carol.ID))
	require.NoError(t, json.Unmarshal(resp.Body.Bytes(), &got))
	assert.Equal(t, followResponse{Notify: false, BigHousehold: true}, got, "Carol's own choice stands; ten is a big household")
}
