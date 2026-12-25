package main

import (
	"os"
	"runtime/debug"
	"strconv"
	"strings"
)

// fitMemory has the garbage collector work harder as the container's memory
// limit comes near, instead of the kernel ending the process there. GOMEMLIMIT
// set by hand wins; without a limit nothing changes.
func fitMemory() {
	if os.Getenv("GOMEMLIMIT") == "" {
		if limit := containerMemory("/sys/fs/cgroup"); limit > 0 {
			debug.SetMemoryLimit(goMemory(limit))
		}
	}
}

// goMemory is what of the container's memory Go may count on. The rest is
// for what it does not see: the binary's own pages, sockets, cwebp and, in
// the one image, nginx.
func goMemory(container int64) int64 { return container / 10 * 7 }

// containerMemory reads the limit Docker set (cgroup v2, then v1), 0 when
// there is none.
func containerMemory(root string) int64 {
	for _, name := range []string{"/memory.max", "/memory/memory.limit_in_bytes"} {
		raw, err := os.ReadFile(root + name)
		if err != nil {
			continue
		}
		// v2 says "max" without a limit, v1 a number no machine has.
		if n, err := strconv.ParseInt(strings.TrimSpace(string(raw)), 10, 64); err == nil && n > 0 && n < 1<<50 {
			return n
		}
		return 0
	}
	return 0
}
