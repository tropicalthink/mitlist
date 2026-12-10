package handlers

import (
	"bytes"
	"context"
	"encoding/base64"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// An install's push relay key (plans/056 2c) is stored with its token, read
// back with the owner's language for the relay sender, never echoed by the
// API, and cleared when the install registers again without one.
func TestDeviceToken_RelayKey(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "relay-key@example.com", "password1234")
	_, err := testDB.Exec(context.Background(), `UPDATE users SET language = 'de' WHERE id = $1`, user.ID)
	require.NoError(t, err)
	token := generateTestToken(user.ID)
	key := bytes.Repeat([]byte{7}, 32)
	devices := func() map[uuid.UUID][]byte {
		rows, err := newTestAuthRepo().ListDeviceTokensByUserIDs(context.Background(), []uuid.UUID{user.ID})
		require.NoError(t, err)
		out := map[uuid.UUID][]byte{}
		for _, dt := range rows[user.ID] {
			require.Equal(t, "de", dt.Language)
			out[dt.ID] = dt.RelayKey
		}
		return out
	}

	rec := execRequest(t, router, http.MethodPost, "/api/v1/auth/device-tokens", map[string]any{
		"platform": "ios", "token": "fcm-token-with-key", "relay_key": base64.StdEncoding.EncodeToString(key),
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	require.NotContains(t, rec.Body.String(), "relay_key")
	require.NotContains(t, rec.Body.String(), base64.StdEncoding.EncodeToString(key))
	var created struct {
		ID uuid.UUID `json:"id"`
	}
	parseJSONResponse(t, rec, &created)
	require.Equal(t, map[uuid.UUID][]byte{created.ID: key}, devices())

	// An older build registers the same token without a key.
	rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/device-tokens", map[string]any{
		"platform": "ios", "token": "fcm-token-with-key",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	parseJSONResponse(t, rec, &created)
	require.Equal(t, map[uuid.UUID][]byte{created.ID: nil}, devices())

	for _, bad := range []string{"not base64!", base64.StdEncoding.EncodeToString(key[:16])} {
		rec = execRequest(t, router, http.MethodPost, "/api/v1/auth/device-tokens", map[string]any{
			"platform": "android", "token": "another-token", "relay_key": bad,
		}, token)
		requireStatus(t, rec, http.StatusBadRequest)
	}
	require.Len(t, devices(), 1, "a refused key registers nothing")
}
