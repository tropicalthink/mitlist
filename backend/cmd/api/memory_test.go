package main

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestContainerMemory(t *testing.T) {
	for name, c := range map[string]struct {
		file, says string
		want       int64
	}{
		"limited":         {"memory.max", "536870912\n", 512 << 20},
		"no limit":        {"memory.max", "max\n", 0},
		"older, limited":  {"memory/memory.limit_in_bytes", "536870912\n", 512 << 20},
		"older, no limit": {"memory/memory.limit_in_bytes", "9223372036854771712\n", 0},
		"not in a cgroup": {"else", "", 0},
	} {
		t.Run(name, func(t *testing.T) {
			root := t.TempDir()
			require.NoError(t, os.MkdirAll(filepath.Dir(filepath.Join(root, c.file)), 0o755))
			require.NoError(t, os.WriteFile(filepath.Join(root, c.file), []byte(c.says), 0o600))
			require.Equal(t, c.want, containerMemory(root))
		})
	}
	require.Less(t, goMemory(512<<20), int64(400<<20))
}
