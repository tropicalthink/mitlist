package storage

import (
	"context"
	"errors"
	"io/fs"
	"os"
	"path"
	"syscall"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/s3"

	"github.com/mitlist-app/mitlist/internal/watch"
)

const checkEvery = 15 * time.Minute

var errUnusable = watch.As(watch.Failed, errors.New("the storage directory cannot be used"))

// Watch has the storage looked at now and then: S3 is asked for a file that
// is not there, the disk takes an empty one and gives it back.
func (s *Service) Watch() {
	switch b := s.b.(type) {
	case *s3Backend:
		watch.Here().InUse(watch.Storage, checkEvery, b.check)
	case *LocalStore:
		watch.Here().InUse(watch.Storage, checkEvery, b.check)
	case nil:
		if s.unusable {
			watch.Here().InUse(watch.Storage, checkEvery, func(context.Context) error { return errUnusable })
		}
	}
}

func (s *s3Backend) check(ctx context.Context) error {
	if s.client == nil {
		return watch.As(watch.Failed, errors.New("no storage client"))
	}
	out, err := s.client.GetObject(ctx, &s3.GetObjectInput{Bucket: aws.String(s.bucket), Key: aws.String("watch/nothing-here")})
	if err == nil {
		_ = out.Body.Close()
		return nil
	}
	var api interface{ ErrorCode() string }
	if errors.As(err, &api) && api.ErrorCode() == "AccessDenied" {
		// What S3 says about a missing file to a key that may not list.
		return watch.ErrNoNews
	}
	return err
}

func (l *LocalStore) check(context.Context) error {
	probe := path.Join(tmpDir, ".write-probe")
	if err := l.root.WriteFile(probe, []byte("ok"), filePerm); err != nil {
		return diskNews(err)
	}
	_ = l.root.Remove(probe)
	return nil
}

// noted records how using the storage went, and hands err on.
func (s *Service) noted(err error) error {
	news := err
	if s.local != nil {
		news = diskNews(err)
	}
	watch.Note(watch.Storage, news)
	return err
}

// diskNews is what an error of the local store says about the disk: nothing,
// when it is about a file that is not there or an upload that broke off.
func diskNews(err error) error {
	var pathErr *fs.PathError
	var linkErr *os.LinkError
	switch {
	case err == nil:
		return nil
	case errors.Is(err, fs.ErrNotExist):
		return watch.ErrNoNews
	case errors.Is(err, syscall.ENOSPC), errors.Is(err, syscall.EDQUOT):
		return watch.As(watch.Quota, err)
	case errors.As(err, &pathErr), errors.As(err, &linkErr):
		return watch.As(watch.Failed, err)
	}
	return watch.ErrNoNews
}
