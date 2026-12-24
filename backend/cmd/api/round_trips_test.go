package main

import (
	"bufio"
	"fmt"
	"os"
	"slices"
	"sort"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// roundTripsFile holds how many round trips to Postgres, one after another,
// a request of each route may take before it is answered.
const roundTripsFile = "testdata/round_trips.txt"

// The server that does not have the database beside it pays the way to the
// other one (10 ms) for every round trip of a request (plans/073), and nobody
// notices one more while the database is next door. So every route has a
// ceiling. A route that needs another trip after all, or a new one:
//
//	UPDATE_ROUND_TRIPS=1 go test ./cmd/api -run TestRoundTrips
//
// and the diff of the file is what the change costs.
func TestRoundTripsPerRoute(t *testing.T) {
	newAPIServer(t) // the test database is there, and migrated
	dbURL := os.Getenv("TEST_DATABASE_URL")
	if dbURL == "" {
		dbURL = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	rig := newSpeedRig(t, dbURL, 10*time.Millisecond)
	h := rig.seed(t, "Trips"+uuid.NewString()[:6])

	ceilings := readRoundTrips(t)
	update := os.Getenv("UPDATE_ROUND_TRIPS") == "1"
	got := map[string]int{}
	for _, c := range rig.speedCases(t, h) {
		ceiling, known := ceilings[c.name]
		if !known && !update {
			t.Errorf("%s has no ceiling in %s", c.name, roundTripsFile)
			continue
		}
		if strings.Contains(c.name, "(100 ") {
			ceiling += 2 // a message this long crosses in parts, which a slow machine counts
		}
		// A busy machine can only make a request look longer, by parting
		// what was sent together: the shortest of a few is the route's.
		var tries []int
		for range 5 {
			_, _, n, _, last := rig.measure(c, 1)
			if c.status == 0 && (last.status >= 300 || last.status == 0) || c.status > 0 && last.status != c.status {
				t.Errorf("%s answers %d %s", c.name, last.status, trunc(last.body))
				break
			}
			tries = append(tries, n.Deep)
			if !update && n.Deep <= ceiling || update && len(tries) == 3 {
				break
			}
		}
		if len(tries) == 0 {
			continue
		}
		slices.Sort(tries)
		got[c.name] = tries[len(tries)/2]
		if !update && tries[0] > ceiling {
			t.Errorf("%s takes %d round trips to the database, its ceiling is %d", c.name, tries[0], ceiling)
		}
	}
	if update {
		writeRoundTrips(t, got)
	}
}

func readRoundTrips(t testing.TB) map[string]int {
	t.Helper()
	out := map[string]int{}
	f, err := os.Open(roundTripsFile)
	if os.IsNotExist(err) {
		return out
	}
	require.NoError(t, err)
	defer f.Close()
	for lines := bufio.NewScanner(f); lines.Scan(); {
		n, name, ok := strings.Cut(strings.TrimSpace(lines.Text()), " ")
		if !ok || n == "#" {
			continue
		}
		trips, err := strconv.Atoi(n)
		require.NoError(t, err, lines.Text())
		out[strings.TrimSpace(name)] = trips
	}
	return out
}

func writeRoundTrips(t testing.TB, trips map[string]int) {
	t.Helper()
	names := make([]string, 0, len(trips))
	for name := range trips {
		names = append(names, name)
	}
	sort.Slice(names, func(i, j int) bool {
		a, b := names[i], names[j]
		_, pathA, _ := strings.Cut(a, " ")
		_, pathB, _ := strings.Cut(b, " ")
		if pathA != pathB {
			return pathA < pathB
		}
		return a < b
	})
	var b strings.Builder
	b.WriteString("# Round trips to Postgres before a request is answered (TestRoundTripsPerRoute).\n")
	for _, name := range names {
		fmt.Fprintf(&b, "%2d %s\n", trips[name], name)
	}
	require.NoError(t, os.MkdirAll("testdata", 0o755))
	require.NoError(t, os.WriteFile(roundTripsFile, []byte(b.String()), 0o644))
}
