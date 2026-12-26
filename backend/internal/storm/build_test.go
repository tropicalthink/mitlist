// Package storm lives the lives of made-up households against the whole
// server, through its real HTTP API: two API processes on one Postgres, with
// weeks passing in seconds. It keeps a simple model of what must be true
// (money adds up, nothing twice, nothing lost, nobody sees what is not
// theirs) and checks it all the time. Everything is drawn from a seed, and a
// failure prints the seed, what was wrong and the shortest life that still
// goes wrong.
//
// Skipped unless MITLIST_STORM=1. TEST_DATABASE_URL names a Postgres whose
// user may create databases; the run makes its own and drops it.
//
//	MITLIST_STORM=1 TEST_DATABASE_URL=postgres://... go test ./internal/storm -count=1
//
// That is the short run: two seeds in every mix, under two minutes, the one CI
// takes. The long one, by hand, a few seconds a life:
//
//	MITLIST_STORM=1 STORM_SEEDS=1-500 STORM_WORKERS=4 TEST_DATABASE_URL=... go test ./internal/storm -count=1 -timeout 24h
//
//	STORM_SEEDS=7 or 1-500  which lives, each lived in every mix
//	STORM_MIX=bad,live      only these mixes (see mixes in storm_test.go)
//	STORM_STEPS=200         how long each life is (60)
//	STORM_WORKERS=4         lives at once, each with its own database and servers (2)
//	STORM_CONNS=5           few database connections, so whoever holds one while waiting for another shows
//	STORM_SRC=/path         the backend directory of another checkout to test instead of this one
//	STORM_KNOWN=regexp      faults to leave out, such as those a branch does not have mended yet
//	STORM_RACE=1            the servers built with the race detector
//	STORM_SHRINK=0          report a failure as it is, without looking for a shorter life
//	STORM_TAIL=60           how much of a failing life is printed (25 lines); STORM_LOG=1 prints all of it as it happens
//	STORM_TALLY=1           how often each route gave each answer
//	STORM_AGAIN=10          TestPhonesOnOneList only: each seed so many times
//
// TestPhonesOnOneList (phones_test.go) is the other half: four phones at the
// same few lines at once, in batches (POST /lists/ops) and one by one, over
// both servers, with answers lost and requests sent twice, and someone removed
// or signed out halfway, while three open lists write down only what the live
// events say (contracts/live). Run it after touching
// repositories/list_ahead.go, services/list_contents.go, internal/trip or the
// idempotency record:
//
//	MITLIST_STORM=1 STORM_SEEDS=1-300 TEST_DATABASE_URL=... go test ./internal/storm -run Phones -count=1 -timeout 2h
//
// A failing life prints the line that lives it again. The crowd mixes do
// several things at the same moment: the same seed asks the same, but the order
// the server sees may differ, so repeat them.
//
// A new route: add a step to ops_test.go or more_test.go (register), with what
// the household is told, and a view to house_test.go when it is something
// people see. What must always be true of the rows goes into laws in
// check_test.go.
package storm

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

// The API binary under test is the real one with two additions, made with
// "go build -overlay" so that no source file changes: its clock can be
// moved, and its jobs run when told to instead of on their schedule.

var apiBinary = sync.OnceValues(func() (string, error) {
	src := os.Getenv("STORM_SRC")
	if src == "" {
		src = "../.."
	}
	return buildAPI(src)
})

var oldTree string

// oldAPIBinary is the server of the release STORM_OLD names, by its tag.
var oldAPIBinary = sync.OnceValues(func() (string, error) {
	tag := os.Getenv("STORM_OLD")
	dir, err := os.MkdirTemp("", "mitlist-storm-old-")
	if err != nil {
		return "", err
	}
	// The server reads its migrations from where it was built, so its tree
	// stays as long as it runs.
	oldTree = dir
	root, err := exec.Command("git", "rev-parse", "--show-toplevel").Output()
	if err != nil {
		return "", fmt.Errorf("find the repository: %w", err)
	}
	tree := filepath.Join(dir, "tree.tar")
	archive := exec.Command("git", "-C", strings.TrimSpace(string(root)), "archive", "-o", tree, tag, "backend", "contracts") //nolint:gosec // our own tag
	if out, err := archive.CombinedOutput(); err != nil {
		return "", fmt.Errorf("the server of %s: %w: %s", tag, err, out)
	}
	if out, err := exec.Command("tar", "-x", "-f", tree, "-C", dir).CombinedOutput(); err != nil { //nolint:gosec // our own file
		return "", fmt.Errorf("the server of %s: %w: %s", tag, err, out)
	}
	return buildAPI(filepath.Join(dir, "backend"))
})

func buildAPI(src string) (string, error) {
	src, err := filepath.Abs(src)
	if err != nil {
		return "", err
	}
	dir, err := os.MkdirTemp("", "mitlist-storm-")
	if err != nil {
		return "", err
	}
	goroot := exec.Command("go", "env", "GOROOT")
	goroot.Dir = src
	out, err := goroot.Output()
	if err != nil {
		return "", fmt.Errorf("go env GOROOT: %w", err)
	}
	// A toolchain the go command fetched lies in the module cache, where an
	// overlay may not reach: under this name it lies here.
	root := filepath.Join(dir, "goroot")
	if err := os.Symlink(strings.TrimSpace(string(out)), root); err != nil {
		return "", err
	}
	overlay := map[string]string{}
	put := func(target, content string) error {
		at := filepath.Join(dir, fmt.Sprintf("%d_%s", len(overlay), filepath.Base(target)))
		overlay[target] = at
		return os.WriteFile(at, []byte(content), 0o600)
	}
	patch := func(target string, swaps ...string) error {
		raw, err := os.ReadFile(target) //nolint:gosec // our own sources
		if err != nil {
			return err
		}
		text := string(raw)
		for i := 0; i < len(swaps); i += 2 {
			if !strings.Contains(text, swaps[i]) {
				return fmt.Errorf("%s has no %q any more: mend internal/storm/build_test.go", target, swaps[i])
			}
			text = strings.ReplaceAll(text, swaps[i], swaps[i+1])
		}
		return put(target, text)
	}
	for _, err := range []error{
		// Now, Since and Until answer the moved time; timers and sleeps
		// keep running on the real one.
		patch(filepath.Join(root, "src/time/time.go"),
			"import (\n", "import (\n\t\"sync/atomic\"\n",
			"runtimeNano()-startNano", "runtimeNano()+StormShift.Load()-startNano",
			"\tsec, nsec, mono := runtimeNow()\n", "\tsec, nsec, mono := runtimeNow()\n"+
				"\tif shift := StormShift.Load(); shift != 0 {\n"+
				"\t\tat := int64(nsec) + shift\n\t\tsec, at = sec+at/1e9, at%1e9\n"+
				"\t\tif at < 0 {\n\t\t\tsec, at = sec-1, at+1e9\n\t\t}\n\t\tnsec, mono = int32(at), mono+shift\n\t}\n",
			"\nfunc Now() Time {", "\nfunc Now() Time { return stormNow() }\n\n"+
				"// StormShift moves this process's clock.\nvar StormShift atomic.Int64\n\nfunc stormNow() Time {"),
		patch(filepath.Join(src, "cmd/api/main.go"),
			"\trunner.Start()\n", "\tstormControl(runner)\n"),
		put(filepath.Join(src, "cmd/api/storm_control.go"), controlSource),
		put(filepath.Join(src, "internal/jobs/storm_run.go"), runSource),
	} {
		if err != nil {
			return "", err
		}
	}
	if letters := filepath.Join(src, "internal/services/letters.go"); exists(letters) {
		if err := patch(letters, "letterPoll    = 5 * time.Second", "letterPoll    = 30 * time.Millisecond"); err != nil {
			return "", err
		}
	}
	// Pushes to phones go to whoever STORM_FCM names (post_test.go).
	if fcm := filepath.Join(src, "internal/services/push/fcm.go"); exists(fcm) {
		if err := patch(fcm,
			"import (\n", "import (\n\t\"cmp\"\n\t\"os\"\n",
			"fmt.Sprintf(\"https://fcm.googleapis.com/v1/", "fmt.Sprintf(cmp.Or(os.Getenv(\"STORM_FCM\"), \"https://fcm.googleapis.com\")+\"/v1/"); err != nil {
			return "", err
		}
	}
	if conns := os.Getenv("STORM_CONNS"); conns != "" {
		// Few database connections: whoever holds one and needs a second stands out.
		if err := patch(filepath.Join(src, "internal/db/db.go"),
			"poolCfg.MaxConns = defaultMaxConns", "poolCfg.MaxConns = "+conns); err != nil {
			return "", err
		}
	}
	list, err := json.Marshal(map[string]any{"Replace": overlay})
	if err != nil {
		return "", err
	}
	overlayFile := filepath.Join(dir, "overlay.json")
	if err := os.WriteFile(overlayFile, list, 0o600); err != nil {
		return "", err
	}
	bin := filepath.Join(dir, "api")
	args := []string{"build", "-overlay", overlayFile, "-o", bin}
	if os.Getenv("STORM_RACE") == "1" {
		args = append(args, "-race")
	}
	build := exec.Command(filepath.Join(root, "bin/go"), append(args, "./cmd/api")...) //nolint:gosec // our own build
	build.Dir = src
	build.Env = append(os.Environ(), "GOROOT="+root, "GOTOOLCHAIN=local")
	if out, err := build.CombinedOutput(); err != nil {
		return "", fmt.Errorf("build api: %w: %s", err, out)
	}
	return bin, nil
}

func exists(file string) bool {
	_, err := os.Stat(file)
	return err == nil
}

const controlSource = `package main

import (
	"net/http"
	"os"
	"strconv"
	"time"

	"github.com/mitlist-app/mitlist/internal/jobs"
)

func stormControl(runner *jobs.Runner) {
	mux := http.NewServeMux()
	mux.HandleFunc("/clock", func(w http.ResponseWriter, r *http.Request) {
		shift, err := strconv.ParseInt(r.URL.Query().Get("shift"), 10, 64)
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		time.StormShift.Store(shift)
	})
	mux.HandleFunc("/job", func(w http.ResponseWriter, r *http.Request) {
		if !runner.StormRun(r.URL.Query().Get("name")) {
			http.Error(w, "no such job", http.StatusNotFound)
		}
	})
	go func() { panic(http.ListenAndServe(os.Getenv("STORM_CONTROL"), mux)) }()
}
`

const runSource = `package jobs

// StormRun runs one registered job now, as its schedule would.
func (r *Runner) StormRun(name string) bool {
	for id, n := range r.entryNames {
		if n == name {
			r.cron.Entry(id).WrappedJob.Run()
			return true
		}
	}
	return false
}
`

func TestMain(m *testing.M) {
	code := m.Run()
	if os.Getenv("MITLIST_STORM") == "1" {
		if bin, err := apiBinary(); err == nil {
			_ = os.RemoveAll(filepath.Dir(bin))
		}
		if os.Getenv("STORM_OLD") != "" {
			if bin, err := oldAPIBinary(); err == nil {
				_ = os.RemoveAll(filepath.Dir(bin))
			}
			_ = os.RemoveAll(oldTree)
		}
	}
	os.Exit(code)
}
