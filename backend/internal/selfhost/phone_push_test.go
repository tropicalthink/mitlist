package selfhost

import (
	"context"
	"log/slog"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/pushrelay"
	"github.com/mitlist-app/mitlist/internal/services/push"
)

type noProvider struct{}

func (noProvider) SendFCM(context.Context, push.FCMMessage) error { return nil }
func (noProvider) SendWidgetKit(context.Context, string) error    { return nil }

// The check against the relay itself, not a stand-in: it once called a relay
// down that answered 204.
func TestPhonePushCheckKnowsTheRelay(t *testing.T) {
	relay, err := pushrelay.NewServer(pushrelay.Config{DataDir: t.TempDir(), Provider: noProvider{}, Log: slog.New(slog.DiscardHandler), Limits: pushrelay.DefaultLimits()})
	require.NoError(t, err)
	ts := httptest.NewServer(relay.Handler())
	s := &Server{cfg: &config.Config{PushRelayURL: ts.URL + "/"}}
	require.Equal(t, Check{"phone_push", OK, "relay", nil}, s.checkPhonePush(context.Background()))

	ts.Close()
	require.Equal(t, "relay_down", s.checkPhonePush(context.Background()).Code)
}
