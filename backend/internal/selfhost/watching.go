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

// roomAgain is what has to be free before a low disk counts as well again, so
// one that hovers at the line is told once.
const roomAgain = lowDisk + lowDisk/4

// ownDisks are the folders whose disk this server fills: photos and backups.
// A server that keeps both elsewhere has none.
func (s *Server) ownDisks() []string {
	var dirs []string
	if s.cfg.S3BucketName == "" && s.cfg.StorageLocalPath != "" {
		dirs = append(dirs, s.cfg.StorageLocalPath)
	}
	if s.BackupsOn() {
		dirs = append(dirs, s.cfg.BackupPath)
	}
	return dirs
}

// WatchesDisk reports whether there is a disk here to look after.
func (s *Server) WatchesDisk() bool { return len(s.ownDisks()) > 0 }

// LookAtDisk is the watch's question about room. The database is on the same
// machine, nearly always on the same disk, and stops with it: so this is told
// while there are weeks left (2 GB) and not when nothing can be saved.
func (s *Server) LookAtDisk(context.Context) error {
	least := int64(-1)
	for _, dir := range s.ownDisks() {
		if free, _, err := s.diskSpace(dir); err == nil && (least < 0 || free < least) {
			least = free
		}
	}
	switch {
	case least < 0 || least >= lowDisk && least < roomAgain:
		return watch.ErrNoNews
	case least < lowDisk:
		return watch.As(watch.Full, errors.New("only "+humanBytes(least)+" of disk is free"))
	}
	return nil
}
