package handlers

import (
	"bytes"
	"context"
	"encoding/base64"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/pushrelay"
	pushservice "github.com/mitlist-app/mitlist/internal/services/push"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type recordingProvider struct {
	mu   sync.Mutex
	sent []pushservice.FCMMessage
}

func (p *recordingProvider) SendFCM(_ context.Context, msg pushservice.FCMMessage) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.sent = append(p.sent, msg)
	return nil
}

func (p *recordingProvider) SendWidgetKit(context.Context, string) error { return nil }

// A self-hosted server with PUSH_RELAY_URL: a phone that registered its
// token and key gets the notification through the relay, sealed, with the
// placeholder in its owner's language.
func TestPushRelay_NotificationFromRegistrationToRelay(t *testing.T) {
	clearTables(t)
	provider := &recordingProvider{}
	relay, err := pushrelay.NewServer(pushrelay.Config{
		DataDir: t.TempDir(), Provider: provider, Limits: pushrelay.DefaultLimits(),
		Log: slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil)),
	})
	require.NoError(t, err)
	relayServer := httptest.NewServer(relay.Handler())
	t.Cleanup(relayServer.Close)
	client, err := pushrelay.NewClient(relayServer.URL, testCfg.SecretKey)
	require.NoError(t, err)
	push := pushservice.New(testCfg, logger.New("test"), newTestAuthRepo(), newTestGroupRepo(), newTestNotificationRepo(), client)

	router, _ := newAuthRouter(t)
	user := createTestUser(t, "relay-e2e@example.com", "password1234")
	_, err = testDB.Exec(context.Background(), `UPDATE users SET language = 'fr' WHERE id = $1`, user.ID)
	require.NoError(t, err)
	key := bytes.Repeat([]byte{9}, 32)
	rec := execRequest(t, router, http.MethodPost, "/api/v1/auth/device-tokens", map[string]any{
		"platform": "android", "token": "phone-token", "relay_key": base64.StdEncoding.EncodeToString(key),
	}, generateTestToken(user.ID))
	requireStatus(t, rec, http.StatusCreated)

	payload := `{"title":"Chores","body":"Take out the bins is yours today"}`
	require.NoError(t, push.SendToUser(user.ID, payload))

	require.Len(t, provider.sent, 1)
	msg := provider.sent[0].Message
	require.Equal(t, "phone-token", msg.Token)
	require.Equal(t, "Du nouveau dans ton foyer", msg.Notification.Body)
	opened, err := pushrelay.Open(key, msg.Data["c"])
	require.NoError(t, err)
	require.Equal(t, payload, string(opened))
}
