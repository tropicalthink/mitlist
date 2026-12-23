//go:build !unix

package selfhost

import (
	"errors"
	"os"
)

// LeaveRoot does nothing here: the self-host images run on Linux.
func LeaveRoot() error { return nil }

func diskSpace(string) (free, total int64, err error) {
	return 0, 0, errors.New("disk space is not known on this system")
}

func lockFile(*os.File) error { return nil }
