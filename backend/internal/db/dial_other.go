//go:build !linux

package db

import "syscall"

func limitUnacknowledged(_, _ string, _ syscall.RawConn) error { return nil }
