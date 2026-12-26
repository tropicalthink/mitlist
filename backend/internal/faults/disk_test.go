package faults

import (
	"fmt"
	"net/url"
	"os"
	"os/exec"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// The disk under the database fills up while a household uses the app, as on
// a self-host's one small machine: nothing can be saved until somebody makes
// room, and then everything people did meanwhile is saved, once, without
// anyone restarting anything.
//
// It makes its own Postgres on a disk of 300 MB in memory and needs Docker:
//
//	MITLIST_FAULTS=1 MITLIST_FULL_DISK=1 TEST_DATABASE_URL=- go test ./internal/faults -run TestAFullDisk -v
func TestAFullDiskLosesNothing(t *testing.T) {
	if os.Getenv("MITLIST_FULL_DISK") != "1" {
		t.Skip("set MITLIST_FULL_DISK=1 to fill a disk under the database (needs Docker)")
	}
	name := "mitlist-worstday-disk-" + strings.ToLower(freePort(t))
	docker := func(args ...string) string {
		t.Helper()
		out, err := exec.Command("docker", args...).CombinedOutput()
		require.NoError(t, err, "docker %v: %s", args, out)
		return strings.TrimSpace(string(out))
	}
	t.Cleanup(func() {
		_ = exec.Command("docker", "rm", "-f", name, name+"-hold").Run()
		_ = exec.Command("docker", "volume", "rm", name).Run()
	})
	docker("volume", "create", "--opt", "type=tmpfs", "--opt", "device=tmpfs", "--opt", "o=size=300m", name)
	// Holds the disk while the database is down, and fills and empties it.
	docker("run", "-d", "--name", name+"-hold", "--memory", "400m", "-v", name+":/disk", "--entrypoint", "sleep", "postgres:16-alpine", "3600")
	port := freePort(t)
	docker("run", "-d", "--name", name, "--memory", "500m", "--restart", "unless-stopped", "-p", "127.0.0.1:"+port+":5432",
		"--log-opt", "max-size=1m", "--tmpfs", "/tmp", "--tmpfs", "/var/run/postgresql",
		"-e", "POSTGRES_USER=mitlist", "-e", "POSTGRES_PASSWORD=mitlist", "-e", "PGDATA=/disk/data", "-v", name+":/disk",
		"postgres:16-alpine", "-c", "max_wal_size=48MB", "-c", "min_wal_size=32MB")
	t.Setenv("TEST_DATABASE_URL", (&url.URL{Scheme: "postgres", User: url.UserPassword("mitlist", "mitlist"),
		Host: "127.0.0.1:" + port, Path: "/mitlist", RawQuery: "sslmode=disable"}).String())
	eventually(t, time.Minute, "the database", func() bool {
		return exec.Command("docker", "exec", name, "pg_isready", "-h", "127.0.0.1", "-U", "mitlist").Run() == nil
	})

	w := newWorld(t)
	n := w.start(w.url)
	h := w.home(n, 3)
	const each = 60
	var wg sync.WaitGroup
	errs := make(chan error, 1000)
	for i, p := range h.people {
		wg.Go(func() {
			for j := range each {
				if a, err := p.outbox(func() *node { return n }, "POST", "/expenses", h.expense(p, 1000+j, fmt.Sprintf("e%d-%d", i, j)), 3*time.Minute); err != nil {
					errs <- fmt.Errorf("expense: %w (%s)", err, a.body)
				}
				if _, err := p.outbox(func() *node { return n }, "POST", "/lists/"+h.list+"/items", map[string]any{"name": fmt.Sprintf("i%d-%d", i, j), "quantity": 1}, 3*time.Minute); err != nil {
					errs <- fmt.Errorf("item: %w", err)
				}
				time.Sleep(100 * time.Millisecond)
			}
		})
	}
	time.Sleep(time.Second)
	_ = exec.Command("docker", "exec", name+"-hold", "dd", "if=/dev/zero", "of=/disk/photos", "bs=1M").Run()
	t.Logf("the disk: %s", docker("exec", name+"-hold", "sh", "-c", "df -m /disk | tail -1"))
	// The log goes on in the pieces it has; the next one does not fit.
	_ = exec.Command("docker", "exec", name, "psql", "-U", "mitlist", "-c", "SELECT pg_switch_wal()").Run()
	time.Sleep(40 * time.Second)
	before := h.people[0].count(503) + h.people[1].count(503) + h.people[2].count(503)
	t.Logf("full for 40 s: %d answers \"try later\"; the database: %s", before, docker("ps", "-a", "--filter", "name=^"+name+"$", "--format", "{{.Status}}"))
	require.NotZero(t, before, "the disk was not full enough to matter")

	docker("exec", name+"-hold", "rm", "/disk/photos")
	room := time.Now()
	wg.Wait()
	t.Logf("everything saved %s after there was room", time.Since(room).Round(time.Second))
	close(errs)
	for err := range errs {
		t.Error(err)
	}
	for _, status := range []int{401, 403, 404, 500} {
		var c int64
		for _, p := range h.people {
			c += p.count(status)
		}
		if c != 0 {
			t.Errorf("%d answers of %d while the disk was full", c, status)
		}
	}
	require.EqualValues(t, each*3, w.one("SELECT count(*) FROM expenses"))
	require.EqualValues(t, each*3, w.one("SELECT count(DISTINCT description) FROM expenses"))
	require.EqualValues(t, each*3, w.one("SELECT count(*) FROM list_items"))
	w.moneyAddsUp()
}
