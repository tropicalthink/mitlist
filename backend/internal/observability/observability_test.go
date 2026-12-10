package observability

import (
	"strings"
	"testing"

	"github.com/getsentry/sentry-go"
)

func TestScrubEventKeepsNoBodiesTokensOrEmails(t *testing.T) {
	event := sentry.NewEvent()
	event.Request = &sentry.Request{
		URL:         "https://api.example.com/api/v1/invites/SECRETCODE/preview",
		Method:      "POST",
		Data:        `{"email":"ann@example.com","password":"hunter2hunter2"}`,
		QueryString: "token=abc",
		Cookies:     "session=xyz",
		Headers: map[string]string{
			"Authorization":        "Bearer abc",
			"X-Firebase-AppCheck":  "attest",
			"X-Mitlist-Install-ID": "install",
			"Content-Type":         "application/json",
			"X-Request-ID":         "req-1",
		},
		Env: map[string]string{"REMOTE_ADDR": "203.0.113.9"},
	}
	event.User = sentry.User{ID: "user-1", Email: "ann@example.com", IPAddress: "203.0.113.9", Username: "ann"}
	event.Message = "send to ann@example.com failed"
	event.Exception = []sentry.Exception{{Value: `duplicate key (email)=(ann@example.com)`}}
	event.Tags["path"] = "/api/v1/shared-recipes/tok123/save"
	event.Contexts["log"] = sentry.Context{"email": "ann@example.com", "nested": map[string]any{"to": "bob@example.org"}}

	out := scrubEvent(event, nil)

	r := out.Request
	if r.Data != "" || r.QueryString != "" || r.Cookies != "" || r.Env != nil {
		t.Fatalf("request body, query, cookies or env kept: %+v", r)
	}
	for _, h := range []string{"Authorization", "X-Firebase-AppCheck", "X-Mitlist-Install-ID"} {
		if _, ok := r.Headers[h]; ok {
			t.Fatalf("header %s kept", h)
		}
	}
	if r.Headers["Content-Type"] == "" || r.Headers["X-Request-ID"] != "req-1" {
		t.Fatalf("allowed headers dropped: %v", r.Headers)
	}
	if strings.Contains(r.URL, "SECRETCODE") {
		t.Fatalf("invite code kept in URL: %s", r.URL)
	}
	if u := out.User; u.ID != "user-1" || u.Email != "" || u.IPAddress != "" || u.Username != "" || u.Name != "" {
		t.Fatalf("user kept more than the id: %+v", out.User)
	}
	if strings.Contains(out.Tags["path"], "tok123") {
		t.Fatalf("share token kept in tag: %s", out.Tags["path"])
	}
	all := out.Message + out.Exception[0].Value + out.Contexts["log"]["email"].(string) +
		out.Contexts["log"]["nested"].(map[string]any)["to"].(string)
	if strings.Contains(all, "@example") {
		t.Fatalf("email address kept: %s", all)
	}
}
