//go:build !unix

package selfhost

import "os"

// LeaveRoot does nothing here: the self-host images run on Linux.
func LeaveRoot() error { return nil }

func lockFile(*os.File) error { return nil }
