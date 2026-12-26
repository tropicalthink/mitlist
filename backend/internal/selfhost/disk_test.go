package selfhost

import (
	"bytes"
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// A disk that is running full is told while there are weeks left, once, and is
// well again only with room to spare. The fullest of the disks counts.
func TestADiskRunningFullIsNoticed(t *testing.T) {
	free := map[string]int64{"/photos": 30 << 30, "/backups": 30 << 30}
	s := New(&config.Config{StorageLocalPath: "/photos", BackupPath: "/backups"}, "test")
	s.diskSpace = func(path string) (int64, int64, error) { return free[path], 60 << 30, nil }
	look := func() string {
		switch err := s.LookAtDisk(context.Background()); {
		case err == nil:
			return "well"
		case errors.Is(err, watch.ErrNoNews):
			return "no news"
		default:
			return string(watch.KindOf(err)) + ": " + err.Error()
		}
	}
	for _, step := range []struct {
		left int64
		want string
	}{{30 << 30, "well"}, {2200 << 20, "no news"}, {1900 << 20, "full: only 1.9 GB of disk is free"}, {2200 << 20, "no news"}, {3 << 30, "well"}} {
		free["/backups"] = step.left
		if got := look(); got != step.want {
			t.Errorf("%d MB free: %q, want %q", step.left>>20, got, step.want)
		}
	}
	if New(&config.Config{S3BucketName: "photos", StorageLocalPath: "/photos"}, "test").WatchesDisk() {
		t.Error("a server that keeps nothing here has no disk to watch")
	}
}

// Whoever runs a self-host gets a mail in their language that says what is
// wrong and where to look. Not for mail itself, not for small things.
func TestTheOwnersMail(t *testing.T) {
	now := time.Now()
	for language, w := range ownerMails {
		seen := map[string]bool{}
		for _, o := range []watch.Outage{{Service: watch.Disk}, {Service: watch.Backups}, {Service: watch.PushRelay}, {Service: watch.Disk, ClosedAt: &now}} {
			subject, body := ownerMail(o, language, "https://home.example/you/server")
			if subject == "" || !strings.Contains(body, "https://home.example/you/server") || !strings.Contains(subject, "mitlist") || seen[body] {
				t.Errorf("%s %s: %q %q", language, o.Service, subject, body)
			}
			seen[body] = true
		}
		if w == (ownerWords{}) {
			t.Error(language)
		}
	}
	if subject, _ := ownerMail(watch.Outage{Service: watch.Disk}, "de_AT", ""); subject != ownerMails["de"].subject {
		t.Error(subject)
	}
	for s, want := range map[watch.Service]bool{watch.Disk: true, watch.Backups: true, watch.Storage: true, watch.Job("chore-reminder"): true,
		watch.MailSMTP: false, watch.FXRates: false, watch.GateUpload.Service(): false} {
		if ownersConcern(s) != want {
			t.Errorf("%s: %v", s, !want)
		}
	}
	// The hosted service has no status page and mails nobody.
	err := New(&config.Config{}, "test").TellOwner(context.Background(), watch.Outage{Service: watch.Disk}, func(string, string, string, bool) error {
		t.Error("mailed")
		return nil
	})
	if err != nil {
		t.Error(err)
	}
}

// `mitlist outages --json` is read by whatever watches the server: one line
// of words for each, and an empty list when all is well.
func TestOutagesForAMonitor(t *testing.T) {
	since := time.Date(2026, 11, 10, 16, 20, 0, 0, time.UTC)
	var out bytes.Buffer
	if err := writeOutages(&out, []watch.Outage{{Service: watch.MailSES, Kind: watch.Credentials, OpenedAt: since}}, true); err != nil {
		t.Fatal(err)
	}
	if got := out.String(); !strings.Contains(got, `"service":"mail_ses"`) || !strings.Contains(got, "not accepted") || !strings.Contains(got, "10 November") {
		t.Error(got)
	}
	out.Reset()
	if err := writeOutages(&out, nil, true); err != nil || strings.TrimSpace(out.String()) != "[]" {
		t.Errorf("%v %q", err, out.String())
	}
}
