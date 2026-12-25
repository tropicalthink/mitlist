//go:build !linux

package db

import (
	"net"
	"syscall"
)

func limitUnacknowledged(_, _ string, _ syscall.RawConn) error { return nil }

// quiet cannot tell here, so an idle connection is pinged.
func quiet(net.Conn) bool { return false }
