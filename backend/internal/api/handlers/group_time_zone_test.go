package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A household is created in its creator's zone, an admin can change it, and
// an unknown zone is refused when an admin picks it.
func TestGroupTimeZone_CreateAndEdit(t *testing.T) {
	if testDB == nil {
		t.Skip("no database")
	}
	clearTables(t)
	r, _ := newGroupRouter(t)
	owner := createTestUser(t, "tz-owner@example.com", "password123")
	token := generateTestToken(owner.ID)

	rec := execRequest(t, r, http.MethodPost, "/api/v1/groups", map[string]any{"name": "Flat", "time_zone": "Europe/Berlin"}, token)
	requireStatus(t, rec, http.StatusCreated)
	var created models.Group
	parseJSONResponse(t, rec, &created)
	assert.Equal(t, "Europe/Berlin", created.TimeZone)

	rec = execRequest(t, r, http.MethodPatch, "/api/v1/groups/"+created.ID.String(), map[string]any{"time_zone": "America/New_York"}, token)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, r, http.MethodGet, "/api/v1/groups/"+created.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var read models.Group
	parseJSONResponse(t, rec, &read)
	assert.Equal(t, "America/New_York", read.TimeZone)

	rec = execRequest(t, r, http.MethodPatch, "/api/v1/groups/"+created.ID.String(), map[string]any{"time_zone": "Mars/Olympus"}, token)
	requireStatus(t, rec, http.StatusBadRequest)
}

// The app sends its device's zone with every new household and with the
// language. A device whose zone this server cannot read (a browser reporting
// "Etc/Unknown", a custom offset) still creates the household and still
// saves the language; the zone is left to the fallbacks.
func TestGroupTimeZone_AnUnreadableDeviceZoneIsIgnored(t *testing.T) {
	if testDB == nil {
		t.Skip("no database")
	}
	clearTables(t)
	r, _ := newGroupRouter(t)
	authRouter, _ := newAuthRouter(t)
	owner := createTestUser(t, "tz-unknown@example.com", "password123")
	token := generateTestToken(owner.ID)

	for _, zone := range []string{"Etc/Unknown", "GMT+05:30", "Local"} {
		rec := execRequest(t, r, http.MethodPost, "/api/v1/groups", map[string]any{"name": "Flat", "time_zone": zone}, token)
		requireStatus(t, rec, http.StatusCreated)
		var created models.Group
		parseJSONResponse(t, rec, &created)
		assert.Equal(t, "UTC", created.TimeZone, zone)
	}

	rec := execRequest(t, authRouter, http.MethodPatch, "/api/v1/auth/me", map[string]any{"language": "de", "time_zone": "Etc/Unknown"}, token)
	requireStatus(t, rec, http.StatusOK)
	var language string
	require.NoError(t, testDB.QueryRow(context.Background(), "SELECT language FROM users WHERE id = $1", owner.ID).Scan(&language))
	assert.Equal(t, "de", language)
}

// A household with no zone of its own (made before zones, or by an app that
// sent none) follows the zone most of its members' devices report, else UTC.
func TestGroupTimeZone_FollowsMembersUntilChosen(t *testing.T) {
	if testDB == nil {
		t.Skip("no database")
	}
	clearTables(t)
	ctx := context.Background()
	r, _ := newGroupRouter(t)
	users := newTestUserRepo()
	owner := createTestUser(t, "tz-a@example.com", "password123")
	b := createTestUser(t, "tz-b@example.com", "password123")
	c := createTestUser(t, "tz-c@example.com", "password123")

	rec := execRequest(t, r, http.MethodPost, "/api/v1/groups", map[string]any{"name": "Old flat"}, generateTestToken(owner.ID))
	requireStatus(t, rec, http.StatusCreated)
	var g models.Group
	parseJSONResponse(t, rec, &g)
	assert.Equal(t, "UTC", g.TimeZone, "nobody reported a zone yet")
	addTestMembership(t, g.ID, b.ID, "member")
	addTestMembership(t, g.ID, c.ID, "member")

	require.NoError(t, users.SetTimeZone(ctx, owner.ID, "Europe/Lisbon"))
	require.NoError(t, users.SetTimeZone(ctx, b.ID, "Asia/Tokyo"))
	require.NoError(t, users.SetTimeZone(ctx, c.ID, "Asia/Tokyo"))
	zone, err := newTestGroupRepo().HouseholdTimeZone(ctx, g.ID)
	require.NoError(t, err)
	assert.Equal(t, "Asia/Tokyo", zone)

	// A household created after its creator's app reported a zone keeps it.
	rec = execRequest(t, r, http.MethodPost, "/api/v1/groups", map[string]any{"name": "New flat"}, generateTestToken(owner.ID))
	requireStatus(t, rec, http.StatusCreated)
	var fresh models.Group
	parseJSONResponse(t, rec, &fresh)
	assert.Equal(t, "Europe/Lisbon", fresh.TimeZone)
}
