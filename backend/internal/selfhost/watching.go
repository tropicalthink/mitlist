package selfhost

import (
	"context"
	"errors"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// LookAtBackups is the watch's question about backups: the last one failed,
// or the newest is days old though one is due every night.
func (s *Server) LookAtBackups(context.Context) error {
	switch c := s.checkBackup(); {
	case c.State == Fail:
		return watch.As(watch.Failed, errors.New("the last backup failed"))
	case c.Code == "old" && s.cfg.BackupDaily:
		return watch.As(watch.Missing, errors.New("no backup for days"))
	case c.Code == "ok" || c.Code == "old":
		return nil
	}
	return watch.ErrNoNews
}
