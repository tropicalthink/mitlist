package storage

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"syscall"
	"testing"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// A missing file means the bucket and the key are fine; a key the provider
// does not know, or no bucket, is an outage nobody would report otherwise,
// as phones upload past this server.
func TestLookingAtABucket(t *testing.T) {
	status, code := 0, ""
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/xml")
		w.WriteHeader(status)
		_, _ = w.Write([]byte("<Error><Code>" + code + "</Code><Message>m</Message></Error>"))
	}))
	defer srv.Close()
	s := newS3Backend(&config.Config{S3BucketName: "b", S3EndpointURL: srv.URL, AWSRegion: "auto", AWSAccessKeyID: "a", AWSSecretAccessKey: "s"})
	for _, tc := range []struct {
		status int
		code   string
		kind   watch.Kind
	}{
		{404, "NoSuchKey", watch.Recipient}, // which counts as well
		{403, "InvalidAccessKeyId", watch.Credentials},
		{403, "SignatureDoesNotMatch", watch.Credentials},
	} {
		status, code = tc.status, tc.code
		if err := s.check(context.Background()); watch.KindOf(err) != tc.kind {
			t.Errorf("%s: %v is %s, want %s", tc.code, err, watch.KindOf(err), tc.kind)
		}
	}
	status, code = 404, "NoSuchBucket"
	if err := s.check(context.Background()); err == nil || watch.KindOf(err) == watch.Recipient {
		t.Errorf("no bucket: %v is %s", err, watch.KindOf(err))
	}
}

func TestWhatADiskErrorSays(t *testing.T) {
	full := &os.PathError{Op: "write", Path: "x", Err: syscall.ENOSPC}
	if k := watch.KindOf(diskNews(full)); k != watch.Quota {
		t.Errorf("a full disk is %s", k)
	}
	if k := watch.KindOf(diskNews(&os.PathError{Op: "open", Path: "x", Err: syscall.EACCES})); k != watch.Failed {
		t.Errorf("a folder of another owner is %s", k)
	}
	if !errors.Is(diskNews(os.ErrNotExist), watch.ErrNoNews) || !errors.Is(diskNews(context.Canceled), watch.ErrNoNews) {
		t.Error("a missing file or an upload that broke off is no news of the disk")
	}
}
