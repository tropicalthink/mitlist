package pushrelay

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services/push"
)

const testSecret = "test-secret-key-min-32-chars-long!!!"

// liveRelay is a real relay server on a local port, with a fake provider.
type liveRelay struct {
	provider *fakeProvider
	server   *Server
	handler  atomic.Value // http.Handler
	url      string
}

func startRelay(t *testing.T, limits Limits) *liveRelay {
	t.Helper()
	lr := &liveRelay{}
	lr.restart(t, limits)
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		lr.handler.Load().(http.Handler).ServeHTTP(w, r)
	}))
	t.Cleanup(ts.Close)
	lr.url = ts.URL
	return lr
}

// restart replaces the relay with one that has lost its instance store.
func (lr *liveRelay) restart(t *testing.T, limits Limits) {
	t.Helper()
	lr.provider = &fakeProvider{}
	srv, err := NewServer(Config{DataDir: t.TempDir(), Provider: lr.provider, Limits: limits, Log: slog.New(slog.NewTextHandler(&bytes.Buffer{}, nil))})
	require.NoError(t, err)
	lr.server = srv
	lr.handler.Store(srv.Handler())
}

func newClient(t *testing.T, lr *liveRelay) *Client {
	t.Helper()
	c, err := NewClient(lr.url, testSecret)
	require.NoError(t, err)
	return c
}

func onlyFCM(t *testing.T, p *fakeProvider) (push.FCMMessage, string) {
	t.Helper()
	require.Len(t, p.fcm, 1)
	encoded, err := json.Marshal(p.fcm[0])
	require.NoError(t, err)
	return p.fcm[0], string(encoded)
}

func notification(listID uuid.UUID) string {
	return fmt.Sprintf(`{"title":"Aylin added oat milk","body":"Weekly shop","data":{"entity_type":"list","id":"%s","screen":"listDetail"}}`, listID)
}

// What reaches FCM through the relay: the placeholder in the reader's
// language and a ciphertext only the device's key opens back into the
// exact notification. No word of it, and no id, in the clear.
func TestClient_NotificationReachesTheDeviceSealed(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	client := newClient(t, lr)
	key := bytes.Repeat([]byte{0x42}, 32)
	listID := uuid.New()
	payload := notification(listID)
	device := models.DeviceToken{Platform: "android", Token: "device-a", RelayKey: key, Language: "de-AT"}

	require.NoError(t, client.SendNotification(context.Background(), device, payload))

	msg, encoded := onlyFCM(t, lr.provider)
	require.Equal(t, "device-a", msg.Message.Token)
	require.Equal(t, "Neues in deinem Haushalt", msg.Message.Notification.Body)
	for _, secret := range []string{"Aylin", "oat milk", "Weekly", listID.String(), "listDetail"} {
		require.NotContains(t, encoded, secret)
	}
	opened, err := Open(key, msg.Message.Data["c"])
	require.NoError(t, err)
	require.Equal(t, payload, string(opened))
	_, err = Open(bytes.Repeat([]byte{0x43}, 32), msg.Message.Data["c"])
	require.Error(t, err, "another device's key does not open it")
}

// Two notifications about the same list collapse on the device; another
// list's does not.
func TestClient_CollapseFollowsTheEntity(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	client := newClient(t, lr)
	device := models.DeviceToken{Platform: "ios", Token: "device-a"}
	list, other := uuid.New(), uuid.New()

	for _, id := range []uuid.UUID{list, list, other} {
		require.NoError(t, client.SendNotification(context.Background(), device, notification(id)))
	}
	keys := []string{}
	for _, msg := range lr.provider.fcm {
		keys = append(keys, msg.Message.APNS.Headers["apns-collapse-id"])
	}
	require.NotEmpty(t, keys[0])
	require.Equal(t, keys[0], keys[1])
	require.NotEqual(t, keys[0], keys[2])
}

// An older app registered no key: the relay gets no ciphertext at all.
func TestClient_NoDeviceKeyNoCiphertext(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	client := newClient(t, lr)
	device := models.DeviceToken{Platform: "ios", Token: "device-a", Language: "pt"}

	require.NoError(t, client.SendNotification(context.Background(), device, notification(uuid.New())))

	msg, encoded := onlyFCM(t, lr.provider)
	require.NotContains(t, msg.Message.Data, "c")
	require.NotContains(t, encoded, "Aylin")
	require.Equal(t, "New activity in your household", msg.Message.Notification.Body, "no placeholder in Portuguese: English")
}

func TestClient_WidgetRefreshIsSilentAndAnonymous(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	client := newClient(t, lr)
	group := uuid.New()

	require.NoError(t, client.SendWidgetRefresh(context.Background(), models.DeviceToken{Platform: "android", Token: "device-a"}, group))

	msg, encoded := onlyFCM(t, lr.provider)
	require.Nil(t, msg.Message.Notification)
	require.Equal(t, map[string]string{"type": push.WidgetRefreshType}, msg.Message.Data)
	require.NotContains(t, encoded, group.String())
}

func TestClient_WidgetKitPush(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	client := newClient(t, lr)
	require.NoError(t, client.SendWidgetPush(context.Background(), "a1b2c3"))
	require.Equal(t, []string{"a1b2c3"}, lr.provider.widgetKit)

	lr.provider.err = push.ErrAPNSUnregistered
	require.ErrorIs(t, client.SendWidgetPush(context.Background(), "a1b2c3"), push.ErrAPNSUnregistered)
}

// The server forgets a device only when the provider says it is gone, not
// when the relay is busy.
func TestClient_ReportsUnregisteredAndBusyApart(t *testing.T) {
	lr := startRelay(t, Limits{InstancePerMinute: 600, InstanceBurst: 300, TokenPerMinute: 1, TokenBurst: 1, RegisterPerHour: 20})
	client := newClient(t, lr)
	device := models.DeviceToken{Platform: "android", Token: "device-a"}

	lr.provider.err = fmt.Errorf("fcm: %w", push.ErrDeviceUnregistered)
	require.ErrorIs(t, client.SendNotification(context.Background(), device, notification(uuid.New())), push.ErrDeviceUnregistered)

	err := client.SendNotification(context.Background(), device, notification(uuid.New()))
	require.ErrorIs(t, err, push.ErrProviderUnavailable, "rate limited")
	require.False(t, errors.Is(err, push.ErrDeviceUnregistered))
}

// A relay that lost its store (or a fresh relay) learns the instance again
// on the next push, with nothing kept on the server's side.
func TestClient_RegistersAgainWhenTheRelayForgot(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	client := newClient(t, lr)
	device := models.DeviceToken{Platform: "android", Token: "device-a"}
	require.NoError(t, client.SendNotification(context.Background(), device, notification(uuid.New())))

	lr.restart(t, DefaultLimits())
	require.NoError(t, client.SendNotification(context.Background(), device, notification(uuid.New())))
	require.Len(t, lr.provider.fcm, 1)
	require.Equal(t, 1, lr.server.Instances())
}

// Two relays that share nothing stand behind one address (one on each node),
// and requests reach either: every push gets through, each time.
func TestClient_TwoRelaysBehindOneAddress(t *testing.T) {
	relays := []*liveRelay{startRelay(t, DefaultLimits()), startRelay(t, DefaultLimits())}
	var turn atomic.Int64
	front := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		lr := relays[turn.Add(1)%2]
		lr.handler.Load().(http.Handler).ServeHTTP(w, r)
	}))
	t.Cleanup(front.Close)
	client, err := NewClient(front.URL, testSecret)
	require.NoError(t, err)
	for range 6 {
		require.NoError(t, client.SendNotification(context.Background(), models.DeviceToken{Platform: "android", Token: "device-a"}, notification(uuid.New())))
	}
	require.Len(t, relays[0].provider.fcm, 3)
	require.Len(t, relays[1].provider.fcm, 3)
	require.EqualValues(t, 7, turn.Load(), "one registration and six pushes, none sent twice")
}

func TestClient_InstanceFollowsTheSecret(t *testing.T) {
	a, err := NewClient("https://push.example.org", testSecret)
	require.NoError(t, err)
	b, err := NewClient("https://push.example.org/", testSecret)
	require.NoError(t, err)
	c, err := NewClient("https://push.example.org", "another-secret-key-min-32-chars-long")
	require.NoError(t, err)
	require.Equal(t, a.InstanceID(), b.InstanceID())
	require.NotEqual(t, a.InstanceID(), c.InstanceID())

	_, err = NewClient("push.example.org", testSecret)
	require.Error(t, err)
}

// The relay delivers a push and the connection drops before its answer
// arrives: the client's retry must not deliver the notification twice.
func TestClient_RetryAfterALostAnswerDeliversOnce(t *testing.T) {
	lr := startRelay(t, DefaultLimits())
	var dropped atomic.Bool
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		relay := lr.handler.Load().(http.Handler)
		if r.URL.Path == PathPush && dropped.CompareAndSwap(false, true) {
			relay.ServeHTTP(httptest.NewRecorder(), r)
			conn, _, err := w.(http.Hijacker).Hijack()
			require.NoError(t, err)
			_ = conn.Close()
			return
		}
		relay.ServeHTTP(w, r)
	}))
	t.Cleanup(ts.Close)
	client, err := NewClient(ts.URL, testSecret)
	require.NoError(t, err)
	device := models.DeviceToken{Platform: "android", Token: "device-a"}

	require.NoError(t, client.SendNotification(context.Background(), device, notification(uuid.New())))
	require.True(t, dropped.Load())
	require.Len(t, lr.provider.fcm, 1)
}
