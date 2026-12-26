package storm

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// world is one database and the two API processes on it. Lives are lived in
// it one after another; reset empties it in between.
type world struct {
	t     testing.TB
	admin string // a user who may create databases
	url   string // the world's own database
	drop  func() // takes that database away
	db    *pgxpool.Pool
	nodes [2]*node
	shift atomic.Int64 // how far the world's clock is from the real one, in ns
	empty string       // the statement that empties every table lives write to
	// kept are the tables a migration filled: rows of a life are deleted
	// from them, the rest stays.
	kept   []string
	once   sync.Once
	digest string
	owed   string // finds letters that are due

	deadlocks []string
	extra     []string // settings of the servers beside those in launch

	tallyMu sync.Mutex
	tally   map[string]int // "POST /lists 201" to how often
}

type node struct {
	base, control string
	cmd           *exec.Cmd
	ended         chan struct{}
	log           *syncBuffer
}

type syncBuffer struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (s *syncBuffer) Write(p []byte) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.b.Len() > 4<<20 {
		s.b.Reset()
	}
	return s.b.Write(p)
}

func (s *syncBuffer) take() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := s.b.String()
	s.b.Reset()
	return out
}

func newWorld(t testing.TB, settings ...string) *world {
	t.Helper()
	if os.Getenv("MITLIST_STORM") != "1" {
		t.Skip("set MITLIST_STORM=1 to run the household storm")
	}
	admin := os.Getenv("TEST_DATABASE_URL")
	if admin == "" {
		t.Fatal("TEST_DATABASE_URL is not set")
	}
	bin, err := apiBinary()
	if err != nil {
		t.Fatal(err)
	}
	return newWorldOf(t, admin, bin, settings...)
}

func newWorldOf(t testing.TB, admin, bin string, settings ...string) *world {
	t.Helper()
	w := &world{t: t, admin: admin, extra: settings}
	w.found()
	t.Cleanup(func() { w.drop() })
	for i := range w.nodes {
		w.nodes[i] = w.launch(bin, freePort(t), freePort(t))
	}
	var tables []string
	for _, table := range w.strings("SELECT tablename::text FROM pg_tables WHERE schemaname = 'public' AND tablename NOT IN ('storm_clock', 'schema_migrations') ORDER BY 1") {
		if w.count("SELECT count(*) FROM "+table) > 0 {
			w.kept = append(w.kept, table)
		} else {
			tables = append(tables, table)
		}
	}
	w.empty = "TRUNCATE " + strings.Join(tables, ", ")
	return w
}

// found makes the world a database of its own, empty but for the clock.
func (w *world) found() {
	t, admin := w.t, w.admin
	t.Helper()
	ctx := context.Background()
	conn, err := pgx.Connect(ctx, admin)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(ctx)
	name := "storm_" + strings.ReplaceAll(uuid.NewString()[:13], "-", "")
	for _, sql := range []string{
		"CREATE DATABASE " + name,
		// Our now() is found before Postgres's own, also by the defaults
		// the migrations give their columns.
		"ALTER DATABASE " + name + " SET search_path = public, pg_catalog",
	} {
		if _, err := conn.Exec(ctx, sql); err != nil {
			t.Fatal(err)
		}
	}
	w.drop = func() {
		if conn, err := pgx.Connect(ctx, admin); err == nil {
			defer conn.Close(ctx)
			_, _ = conn.Exec(ctx, "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)")
		}
	}
	u, err := url.Parse(admin)
	if err != nil {
		t.Fatal(err)
	}
	u.Path = "/" + name
	w.url = u.String()
	if w.db, err = pgxpool.New(ctx, w.url); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(w.db.Close)
	w.exec("CREATE TABLE storm_clock (shift interval NOT NULL)")
	w.exec("INSERT INTO storm_clock VALUES ('0')")
	w.exec("CREATE FUNCTION public.now() RETURNS timestamptz LANGUAGE sql STABLE PARALLEL SAFE AS 'SELECT pg_catalog.now() + (SELECT shift FROM public.storm_clock)'")
	w.exec("CREATE FUNCTION public.clock_timestamp() RETURNS timestamptz LANGUAGE sql VOLATILE AS 'SELECT pg_catalog.clock_timestamp() + (SELECT shift FROM public.storm_clock)'")
}

func freePort(t testing.TB) string {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	return ln.Addr().String()
}

func (w *world) launch(bin, at, control string) *node {
	w.t.Helper()
	_, port, _ := net.SplitHostPort(at)
	n := &node{base: "http://" + at, control: "http://" + control, log: &syncBuffer{}}
	n.cmd = exec.Command(bin) //nolint:gosec // our own build
	n.cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "HOME=" + os.Getenv("HOME"), "TMPDIR=" + os.Getenv("TMPDIR"),
		"DATABASE_URL=" + w.url, "PORT=" + port, "STORM_CONTROL=" + control,
		"ENVIRONMENT=development", "LOG_LEVEL=WARNING",
		"SECRET_KEY=storm-secret-key-min-32-chars-long!!!!", "SESSION_SECRET_KEY=storm-session-key-min-32-chars-long!!",
		"GUEST_AUTH_ENABLED=true", "GUEST_CREATE_IP_HOURLY_LIMIT=0", "GUEST_CREATE_DEVICE_DAILY_LIMIT=0",
		"INVITE_CODE_GUESSES_PER_IP_HOUR=0", "INVITE_CODE_GUESSES_PER_HOUR=0",
		"PASSWORD_AUTH_ENABLED=true", "TRUSTED_PROXIES=127.0.0.1", "STORAGE_LOCAL_PATH=" + filepath.Join(filepath.Dir(bin), "files"),
		"PUBLIC_API_URL=" + n.base, "ADMIN_USER=storm", "ADMIN_PASS=storm", "ABANDONED_HOUSEHOLD_CLEANUP=delete",
	}
	n.cmd.Env = append(n.cmd.Env, w.extra...)
	n.cmd.Stdout, n.cmd.Stderr = n.log, n.log
	if err := n.cmd.Start(); err != nil {
		w.t.Fatal(err)
	}
	done := make(chan struct{})
	n.ended = done
	go func() { _ = n.cmd.Wait(); close(done) }()
	w.t.Cleanup(func() { _ = n.cmd.Process.Kill(); <-done })
	for deadline := time.Now().Add(2 * time.Minute); ; time.Sleep(50 * time.Millisecond) {
		select {
		case <-done:
			said := n.log.take()
			if strings.Contains(said, "address already in use") {
				return w.launch(bin, freePort(w.t), freePort(w.t)) // someone else took the port meanwhile
			}
			w.t.Fatalf("node ended while starting: %s", said)
		default:
		}
		if res, err := http.Get(n.base + "/readyz"); err == nil {
			_ = res.Body.Close()
			if res.StatusCode == 200 {
				return n
			}
		}
		if time.Now().After(deadline) {
			w.t.Fatalf("node not ready: %s", n.log.take())
		}
	}
}

// relaunch ends both servers as a deploy does and starts bin in their place,
// at their addresses. A server that takes long to say goodbye (v1.0.5 half a
// minute) is not waited for: it answers nobody by then.
func (w *world) relaunch(bin string) {
	w.t.Helper()
	w.stopNodes()
	for i, n := range w.nodes {
		w.nodes[i] = w.launch(bin, strings.TrimPrefix(n.base, "http://"), strings.TrimPrefix(n.control, "http://"))
		if w.nodes[i].base != n.base {
			w.t.Fatalf("someone else took %s", n.base)
		}
	}
	shift := w.shift.Load()
	for _, n := range w.nodes {
		n.tell(w.t, fmt.Sprintf("/clock?shift=%d", shift))
	}
}

func (w *world) stopNodes() {
	for _, n := range w.nodes {
		_ = n.cmd.Process.Signal(syscall.SIGTERM)
	}
	patience := time.Now().Add(2 * time.Second)
	for _, n := range w.nodes {
		select {
		case <-n.ended:
		case <-time.After(time.Until(patience)):
			_ = n.cmd.Process.Kill()
			<-n.ended
		}
	}
}

// ---------------------------------------------------------------------------
// Time
// ---------------------------------------------------------------------------

func (w *world) now() time.Time { return time.Now().Add(time.Duration(w.shift.Load())) }

// setClock moves the clock of the database and both processes.
func (w *world) setClock(at time.Time) {
	w.t.Helper()
	shift := time.Until(at)
	w.shift.Store(int64(shift))
	w.exec("UPDATE storm_clock SET shift = $1", shift)
	for _, n := range w.nodes {
		n.tell(w.t, fmt.Sprintf("/clock?shift=%d", shift))
	}
}

func (n *node) tell(t testing.TB, path string) {
	res, err := http.Get(n.control + path)
	if err != nil {
		t.Fatalf("%s: %v\n%s", path, err, n.log.take())
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		body, _ := io.ReadAll(res.Body)
		t.Fatalf("%s: %d %s", path, res.StatusCode, body)
	}
}

func (w *world) job(n int, name string) { w.nodes[n].tell(w.t, "/job?name="+name) }

// reset ends every life so far and starts the clock at a given moment.
func (w *world) reset(at time.Time) {
	w.t.Helper()
	for try := 0; ; try++ {
		_, err := w.db.Exec(context.Background(), w.empty)
		if err == nil {
			break
		}
		if try == 20 {
			w.t.Fatalf("empty the database: %v", err)
		}
		time.Sleep(100 * time.Millisecond)
	}
	for _, n := range w.nodes {
		n.log.take()
	}
	w.setClock(at)
}

// ---------------------------------------------------------------------------
// The database, past the API
// ---------------------------------------------------------------------------

func (w *world) exec(sql string, args ...any) {
	w.t.Helper()
	if _, err := w.db.Exec(context.Background(), sql, args...); err != nil {
		w.t.Fatalf("%s: %v", sql, err)
	}
}

func (w *world) strings(sql string, args ...any) []string {
	w.t.Helper()
	rows, err := w.db.Query(context.Background(), sql, args...)
	if err != nil {
		w.t.Fatalf("%s: %v", sql, err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		w.t.Fatalf("%s: %v", sql, err)
	}
	return out
}

func (w *world) count(sql string, args ...any) (n int64) {
	w.t.Helper()
	if err := w.db.QueryRow(context.Background(), sql, args...).Scan(&n); err != nil {
		w.t.Fatalf("%s: %v", sql, err)
	}
	return n
}

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

type answer struct {
	status int // 0: no answer
	header http.Header
	body   []byte
	err    error
}

func (a answer) ok() bool { return a.status >= 200 && a.status < 300 }

func (a answer) field(name string) string {
	var v map[string]any
	_ = json.Unmarshal(a.body, &v)
	s, _ := v[name].(string)
	return s
}

func (a answer) short() string {
	if a.status == 0 {
		return fmt.Sprintf("no answer (%v)", a.err)
	}
	s := string(bytes.TrimSpace(a.body))
	if len(s) > 260 {
		s = s[:260] + "…"
	}
	return fmt.Sprintf("%d %s", a.status, s)
}

var requests atomic.Int64

var client = &http.Client{
	Timeout:       30 * time.Second,
	Transport:     &http.Transport{MaxIdleConnsPerHost: 200},
	CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
}

// send is one request as it goes over the wire. cut, when not zero, hangs up
// after that long.
func send(n *node, token, method, path string, header map[string]string, body any, cut time.Duration) answer {
	var raw io.Reader
	switch b := body.(type) {
	case nil:
	case []byte:
		raw = bytes.NewReader(b)
	default:
		enc, err := json.Marshal(b)
		if err != nil {
			return answer{err: err}
		}
		raw = bytes.NewReader(enc)
	}
	ctx := context.Background()
	if cut > 0 {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, cut)
		defer cancel()
	}
	if !strings.HasPrefix(path, "/internal") && !strings.HasPrefix(path, "/metrics") && !strings.HasPrefix(path, "/api/") {
		path = "/api/v1" + path
	}
	req, err := http.NewRequestWithContext(ctx, method, n.base+path, raw)
	if err != nil {
		return answer{err: err}
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	c := requests.Add(1)
	req.Header.Set("X-Forwarded-For", fmt.Sprintf("10.%d.%d.%d", c>>16&255, c>>8&255, c&255))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	for k, v := range header {
		req.Header.Set(k, v)
	}
	res, err := client.Do(req)
	if err != nil {
		return answer{err: err}
	}
	defer res.Body.Close()
	a := answer{status: res.StatusCode, header: res.Header}
	if a.body, a.err = io.ReadAll(res.Body); a.err != nil {
		a.status = 0
	}
	return a
}

// person is someone with an app.
type person struct {
	name           string
	id             string
	mu             sync.Mutex
	token, refresh string
	email          string
	guest          bool
	gone           bool // deleted their account
	old            bool // an app from before most of what the server can do
	node           int  // the server their app talks to
	renew          sync.Mutex
	seen           time.Time // when they last used the app
}

func (p *person) session(a answer) bool {
	var s struct {
		AccessToken  string `json:"access_token"`
		RefreshToken string `json:"refresh_token"`
		User         struct {
			ID string `json:"id"`
		} `json:"user"`
	}
	if !a.ok() || json.Unmarshal(a.body, &s) != nil || s.AccessToken == "" {
		return false
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	p.token = s.AccessToken
	if s.RefreshToken != "" {
		p.refresh = s.RefreshToken
	}
	if s.User.ID != "" {
		p.id = s.User.ID
	}
	return true
}

func (p *person) tokens() (string, string) {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.token, p.refresh
}

var anID = regexp.MustCompile(`/[0-9a-f]{8}-[0-9a-f-]{27}`)

// tallied counts an answer by its route, so that a run can show which
// requests the households make that are always refused (STORM_TALLY=1).
func (w *world) tallied(method, path string, a answer) {
	path, _, _ = strings.Cut(anID.ReplaceAllString(path, "/{id}"), "?")
	w.tallyMu.Lock()
	defer w.tallyMu.Unlock()
	if w.tally == nil {
		w.tally = map[string]int{}
	}
	why := ""
	if a.status >= 400 {
		why = " " + strings.ReplaceAll(a.field("message"), " ", "_")
	}
	w.tally[fmt.Sprintf("%s %s %d%s", method, path, a.status, anID.ReplaceAllString("/"+why, "{id}")[1:])]++
}
