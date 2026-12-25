package storm

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"strconv"
	"syscall"
	"testing"
	"time"
)

// TestServe keeps one world (a database, two servers, a clock that can be
// moved and jobs that run when told) open for someone else to live in: the
// app's own storm, frontend/test/storm, whose phones are the app's real
// repositories and database. Skipped unless STORM_SERVE names a file; the
// world's addresses are written there once it stands.
//
//	MITLIST_STORM=1 STORM_SERVE=/tmp/world.json TEST_DATABASE_URL=... go test ./internal/storm -run 'TestServe$' -count=1 -timeout 0
//
// With STORM_OLD=v1.0.5 it stands on that release's server, as a self-host
// that was not updated does. /upgrade puts this checkout's in its place, on
// the same database, and /renew begins again: an empty database, the old
// server.
//
// It ends when /stop is asked, when the file is taken away, or when the
// process STORM_SERVE_PARENT names is gone.
func TestServe(t *testing.T) {
	file := os.Getenv("STORM_SERVE")
	if file == "" {
		t.Skip("set STORM_SERVE to a file to keep a world open")
	}
	var w *world
	if os.Getenv("STORM_OLD") == "" {
		w = newWorld(t)
	} else {
		bin, err := oldAPIBinary()
		if err != nil {
			t.Fatal(err)
		}
		// Built now: nobody waits for it in the middle of a life.
		if _, err := apiBinary(); err != nil {
			t.Fatal(err)
		}
		w = newWorldOf(t, os.Getenv("TEST_DATABASE_URL"), bin)
	}
	w.reset(time.Now())
	stop := make(chan struct{}, 1)
	mux := http.NewServeMux()
	say := func(rw http.ResponseWriter, err error) {
		if err != nil {
			http.Error(rw, err.Error(), http.StatusInternalServerError)
		}
	}
	// Moves the clock of the database and both servers to ?at= (RFC 3339).
	mux.HandleFunc("/clock", func(rw http.ResponseWriter, r *http.Request) {
		at, err := time.Parse(time.RFC3339, r.URL.Query().Get("at"))
		if err != nil {
			http.Error(rw, err.Error(), http.StatusBadRequest)
			return
		}
		shift := time.Until(at)
		w.shift.Store(int64(shift))
		if _, err := w.db.Exec(r.Context(), "UPDATE storm_clock SET shift = $1", shift); err != nil {
			say(rw, err)
			return
		}
		for _, n := range w.nodes {
			if err := n.ask(fmt.Sprintf("/clock?shift=%d", shift)); err != nil {
				say(rw, err)
				return
			}
		}
	})
	// Runs job ?name= on server ?node= now.
	mux.HandleFunc("/job", func(rw http.ResponseWriter, r *http.Request) {
		n, _ := strconv.Atoi(r.URL.Query().Get("node"))
		say(rw, w.nodes[n%len(w.nodes)].ask("/job?name="+r.URL.Query().Get("name")))
	})
	// Answers the rows of ?sql= as JSON: what is in the database, past the API.
	mux.HandleFunc("/rows", func(rw http.ResponseWriter, r *http.Request) {
		var out []byte
		err := w.db.QueryRow(r.Context(), "SELECT COALESCE(json_agg(t), '[]')::text FROM ("+r.URL.Query().Get("sql")+") t").Scan(&out)
		if err != nil {
			say(rw, err)
			return
		}
		rw.Header().Set("Content-Type", "application/json")
		_, _ = rw.Write(out)
	})
	// Runs ?sql= as it is: time that passes for one person alone (a guest
	// nobody has seen for hours).
	mux.HandleFunc("/exec", func(rw http.ResponseWriter, r *http.Request) {
		_, err := w.db.Exec(r.Context(), r.URL.Query().Get("sql"))
		say(rw, err)
	})
	// What the servers wrote to their logs since the last ask.
	mux.HandleFunc("/logs", func(rw http.ResponseWriter, _ *http.Request) {
		for _, n := range w.nodes {
			_, _ = io.WriteString(rw, n.log.take())
		}
	})
	mux.HandleFunc("/upgrade", func(rw http.ResponseWriter, _ *http.Request) {
		bin, err := apiBinary()
		if err == nil {
			w.relaunch(bin)
		}
		say(rw, err)
	})
	mux.HandleFunc("/renew", func(rw http.ResponseWriter, r *http.Request) {
		bin, err := oldAPIBinary()
		if err != nil {
			say(rw, err)
			return
		}
		w.stopNodes()
		w.db.Close()
		w.drop()
		w.found()
		w.relaunch(bin)
	})
	mux.HandleFunc("/stop", func(http.ResponseWriter, *http.Request) {
		select {
		case stop <- struct{}{}:
		default:
		}
	})
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	srv := &http.Server{Handler: mux, ReadHeaderTimeout: 10 * time.Second}
	go func() { _ = srv.Serve(ln) }()
	defer func() { _ = srv.Shutdown(context.Background()) }()

	info, _ := json.Marshal(map[string]any{
		"nodes":   []string{w.nodes[0].base, w.nodes[1].base},
		"control": "http://" + ln.Addr().String(),
	})
	if err := os.WriteFile(file+".part", info, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(file+".part", file); err != nil {
		t.Fatal(err)
	}
	defer os.Remove(file)
	parent, _ := strconv.Atoi(os.Getenv("STORM_SERVE_PARENT"))
	for {
		select {
		case <-stop:
			return
		case <-time.After(time.Second):
		}
		if !exists(file) {
			return
		}
		if parent > 0 && syscall.Kill(parent, 0) != nil {
			return
		}
	}
}

// ask tells a server's control port something, without ending the test.
func (n *node) ask(path string) error {
	res, err := http.Get(n.control + path)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(res.Body)
		return fmt.Errorf("%s: %d %s", path, res.StatusCode, body)
	}
	return nil
}
