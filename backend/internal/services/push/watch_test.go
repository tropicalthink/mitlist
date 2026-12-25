package push

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/SherClockHolmes/webpush-go"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// Apple says in one status both "this phone is gone" and "I do not know
// you": only the second is an outage.
func TestAPNSRefusalsToldApart(t *testing.T) {
	_, p8 := testAPNSKey(t)
	status, body := 0, ""
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer server.Close()
	client, err := NewAPNSClient(p8, "KEY123", "TEAM123", "me.mitlist", true)
	require.NoError(t, err)
	client.host = server.URL
	for _, tc := range []struct {
		status int
		body   string
		kind   watch.Kind
	}{
		{403, `{"reason":"InvalidProviderToken"}`, watch.Credentials},
		{400, `{"reason":"TopicDisallowed"}`, watch.Permission},
		{429, `{"reason":"TooManyRequests"}`, watch.Recipient},
		{503, `{"reason":"ServiceUnavailable"}`, watch.Unreachable},
	} {
		status, body = tc.status, tc.body
		err := client.push(context.Background(), "abcdef")
		require.Equal(t, tc.kind, watch.KindOf(err), "%s: %v", tc.body, err)
	}
	status, body = 400, `{"reason":"BadDeviceToken"}`
	require.ErrorIs(t, client.push(context.Background(), "abcdef"), ErrAPNSUnregistered)
}

func TestVAPIDHalvesThatDoNotBelongTogether(t *testing.T) {
	private, public, err := webpush.GenerateVAPIDKeys()
	require.NoError(t, err)
	_, other, err := webpush.GenerateVAPIDKeys()
	require.NoError(t, err)
	require.True(t, vapidPairs(public, private))
	require.False(t, vapidPairs(other, private))
	require.False(t, vapidPairs("nonsense", private))
}
