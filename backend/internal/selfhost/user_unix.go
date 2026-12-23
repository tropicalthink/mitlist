//go:build unix

package selfhost

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"syscall"
)

// nobody is the account the image otherwise runs as.
const nobody = 65534

// LeaveRoot is for the image that holds the web server too (selfhost/Dockerfile,
// which sets LEAVE_ROOT): it starts as root, for port 80 and so that a folder
// Docker made on the host becomes writable without anyone running chown. It hands the server's folders to one ordinary user
// and carries on as that user: PUID and PGID when set, else whoever owns the
// backup folder (so the person who made it can read what lands there), else
// nobody. Anywhere else it does nothing.
func LeaveRoot() error {
	if os.Getuid() != 0 || os.Getenv("LEAVE_ROOT") == "" {
		return nil
	}
	backups := os.Getenv("BACKUP_PATH")
	uid, gid := nobody, nobody
	if fi, err := os.Stat(backups); err == nil {
		if st, ok := fi.Sys().(*syscall.Stat_t); ok && st.Uid != 0 {
			uid, gid = int(st.Uid), int(st.Gid)
		}
	}
	for name, id := range map[string]*int{"PUID": &uid, "PGID": &gid} {
		if raw := os.Getenv(name); raw != "" {
			n, err := strconv.Atoi(raw)
			if err != nil || n < 0 {
				return fmt.Errorf("%s must be a number, not %q", name, raw)
			}
			*id = n
		}
	}
	if uid == 0 {
		return nil // asked for: PUID=0
	}
	for _, dir := range []string{os.Getenv("KEYS_PATH"), os.Getenv("STORAGE_LOCAL_PATH"), backups} {
		if dir == "" {
			continue
		}
		if err := os.MkdirAll(dir, 0o750); err != nil {
			return fmt.Errorf("make %s: %w", dir, err)
		}
		// A network share may refuse chown and still be writable; whether it
		// is shows when something is written.
		_ = handOver(dir, uid, gid)
	}
	if err := errors.Join(syscall.Setgroups([]int{gid}), syscall.Setgid(gid), syscall.Setuid(uid)); err != nil {
		return fmt.Errorf("continue as user %d: %w", uid, err)
	}
	return nil
}

// handOver gives dir and what is in it to uid, reading no further than dir
// itself when it already has the right owner.
func handOver(dir string, uid, gid int) error {
	if fi, err := os.Stat(dir); err != nil {
		return err
	} else if st, ok := fi.Sys().(*syscall.Stat_t); ok && int(st.Uid) == uid && int(st.Gid) == gid {
		return nil
	}
	return filepath.WalkDir(dir, func(path string, _ fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		return os.Lchown(path, uid, gid)
	})
}

// diskSpace is what is free for this user and the size of the disk path is on.
func diskSpace(path string) (free, total int64, err error) {
	var st syscall.Statfs_t
	if err := syscall.Statfs(path, &st); err != nil {
		return 0, 0, err
	}
	return int64(st.Bavail) * int64(st.Bsize), int64(st.Blocks) * int64(st.Bsize), nil
}

// lockFile takes an exclusive lock that ends with the process.
func lockFile(f *os.File) error {
	return syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
}
