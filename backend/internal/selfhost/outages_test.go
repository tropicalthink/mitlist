package selfhost

import (
	"strings"
	"testing"
	"time"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// What has not been working for a while shows on the line it belongs to,
// with since when, why and what to do: a mail server that lets us in proves
// nothing about the letters it refuses.
func TestOutagesShowOnTheirLines(t *testing.T) {
	since := time.Date(2026, 11, 10, 16, 20, 0, 0, time.UTC)
	found := []Check{{"storage", OK, "ok", nil}, {"mail", OK, "ok", nil}, {"phone_push", Off, "off", nil}}
	open := []watch.Outage{
		{Service: watch.MailSMTP, Kind: watch.Permission, OpenedAt: since},
		{Service: watch.SignInGoogle, Kind: watch.Credentials, OpenedAt: since},
		{Service: watch.SignInApple, Kind: watch.Unreachable, OpenedAt: since},
		{Service: watch.Job("chore-reminder"), Kind: watch.Missing, OpenedAt: since},
		{Service: watch.Backups, Kind: watch.Failed, OpenedAt: since},
	}
	got := withOutages(found, open)
	if len(got) != 6 {
		t.Fatalf("lines: %+v", got)
	}
	if got[1].Code != "not_sending" || got[1].State != Fail || got[0].Code != "ok" {
		t.Fatalf("mail: %+v", got[1])
	}
	line, fix := got[1].Say()
	if !strings.Contains(line, "10 November") || !strings.Contains(line, "not allowed") || !strings.Contains(fix, "test-mail") {
		t.Fatalf("%s -> %s", line, fix)
	}
	if line, _ := got[5].Say(); !strings.Contains(line, "chore-reminder") {
		t.Fatal(line)
	}
	// Nobody set email up: nothing to say about it.
	off := withOutages([]Check{{"mail", Off, "off", nil}}, open[:1])
	if off[0].Code != "off" || len(off) != 1 {
		t.Fatalf("%+v", off)
	}
}

// Everything the watch can find down has words here.
func TestEveryOutageHasWords(t *testing.T) {
	for _, s := range []watch.Service{
		watch.MailSES, watch.MailSMTP, watch.MailSendGrid, watch.MailBrevo, watch.PushFCM, watch.PushAPNs, watch.PushRelay,
		watch.PushWeb, watch.Turnstile, watch.AppCheck, watch.Storage, watch.SignInGoogle, watch.SignInApple, watch.FXRates,
		watch.YouTube, watch.FlareSolverr, watch.ErrorReports, watch.GateGuestPhone.Service(), watch.GateGuestWeb.Service(),
		watch.GateEmailProven.Service(), watch.GateSignInPass.Service(), watch.GateSignInGoogle.Service(),
		watch.GateSignInApple.Service(), watch.GateRefresh.Service(), watch.GateUpload.Service(), watch.GatePush.Service(),
	} {
		c, ok := outageCheck(watch.Outage{Service: s, Kind: watch.Credentials, OpenedAt: time.Now()})
		line, fix := c.Say()
		if !ok || line == c.Code || fix == "" || c.Title() == "" || s.Title() == string(s) {
			t.Errorf("%s: %+v %q %q", s, c, line, fix)
		}
	}
}
