package oauth

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// What Google answers says whether our key or one person's code is at fault,
// and asking with a code that never was tells a good key from a bad one.
func TestWhyAProviderGaveNoToken(t *testing.T) {
	status, body := 0, ""
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer srv.Close()
	c := NewGoogleClient(&config.Config{GoogleClientID: "id", GoogleClientSecret: "secret", GoogleRedirectURI: "https://x/cb"})
	c.config.Endpoint.TokenURL = srv.URL
	for _, tc := range []struct {
		status int
		body   string
		kind   watch.Kind
		well   bool
	}{
		{400, `{"error":"invalid_grant"}`, watch.Recipient, true},
		{401, `{"error":"invalid_client"}`, watch.Credentials, false},
		{400, `{"error":"redirect_uri_mismatch"}`, watch.Permission, false},
		{503, `oops`, watch.Unreachable, false},
	} {
		status, body = tc.status, tc.body
		_, err := c.exchange("code")
		if err == nil || watch.KindOf(err) != tc.kind {
			t.Errorf("%s: %v is %s, want %s", tc.body, err, watch.KindOf(err), tc.kind)
		}
		if well := asked(nil, err) == nil; well != tc.well {
			t.Errorf("%s: the check says well=%v", tc.body, well)
		}
	}
}
