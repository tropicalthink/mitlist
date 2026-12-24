// Package faults drives real API processes against a real Postgres and breaks
// things on purpose: two nodes on one database, the database gone or slow, a
// node killed in the middle of a request. What it checks is what a household
// would notice: nothing lost, nothing twice, money that adds up, nobody
// signed out.
//
// Skipped unless MITLIST_FAULTS=1. TEST_DATABASE_URL names a Postgres whose
// user may create databases; each test makes its own and drops it.
//
//	MITLIST_FAULTS=1 TEST_DATABASE_URL=postgres://... go test ./internal/faults -v
//
// MITLIST_API_BIN runs a ready-made API binary (another version, say) instead
// of building this one.
package faults

import (
	"bufio"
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
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"
)

var apiBinary = sync.OnceValues(func() (string, error) {
	if bin := os.Getenv("MITLIST_API_BIN"); bin != "" {
		return bin, nil
	}
	dir, err := os.MkdirTemp("", "mitlist-faults-")
	if err != nil {
		return "", err
	}
	bin := filepath.Join(dir, "api")
	if out, err := exec.Command("go", "build", "-o", bin, "../../cmd/api").CombinedOutput(); err != nil {
		return "", fmt.Errorf("build api: %w: %s", err, out)
	}
	return bin, nil
})

func TestMain(m *testing.M) {
	code := m.Run()
	if os.Getenv("MITLIST_FAULTS") == "1" && os.Getenv("MITLIST_API_BIN") == "" {
		if bin, err := apiBinary(); err == nil {
			_ = os.RemoveAll(filepath.Dir(bin))
		}
	}
	if os.Getenv("MITLIST_FAULTS") == "1" {
		_ = os.RemoveAll(uploads())
	}
	os.Exit(code)
}

// world is one database and the nodes on it.
type world struct {
	t    *testing.T
	db   *pgxpool.Pool // straight to Postgres, past every fault
	url  string        // the same, as a URL
	name string
}

func newWorld(t *testing.T) *world {
	t.Helper()
	if os.Getenv("MITLIST_FAULTS") != "1" {
		t.Skip("set MITLIST_FAULTS=1 to run the fault harness")
	}
	admin := os.Getenv("TEST_DATABASE_URL")
	require.NotEmpty(t, admin, "TEST_DATABASE_URL")
	ctx := context.Background()
	conn, err := pgx.Connect(ctx, admin)
	require.NoError(t, err)
	defer conn.Close(ctx)
	name := "faults_" + strings.ReplaceAll(uuid.NewString()[:13], "-", "")
	_, err = conn.Exec(ctx, "CREATE DATABASE "+name)
	require.NoError(t, err)

	u, err := url.Parse(admin)
	require.NoError(t, err)
	u.Path = "/" + name
	w := &world{t: t, url: u.String(), name: name}
	w.db, err = pgxpool.New(ctx, w.url)
	require.NoError(t, err)
	t.Cleanup(func() {
		w.db.Close()
		conn, err := pgx.Connect(ctx, admin)
		if err != nil {
			return
		}
		defer conn.Close(ctx)
		_, _ = conn.Exec(ctx, "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)")
	})
	return w
}

func (w *world) one(sql string, args ...any) (n int64) {
	w.t.Helper()
	require.NoError(w.t, w.db.QueryRow(context.Background(), sql, args...).Scan(&n))
	return n
}

func (w *world) exec(sql string, args ...any) {
	w.t.Helper()
	_, err := w.db.Exec(context.Background(), sql, args...)
	require.NoError(w.t, err)
}

// wire is the network between a node and Postgres, which a test can cut.
type wire struct {
	ln     net.Listener
	target string
	mode   atomic.Int32
	mu     sync.Mutex
	conns  map[net.Conn]bool
}

const (
	wireUp     int32 = iota
	wireDown         // refused, as with Postgres stopped
	wireFrozen       // nothing answers and nothing is refused: the host is gone
)

func (w *world) wire() *wire {
	w.t.Helper()
	u, err := url.Parse(w.url)
	require.NoError(w.t, err)
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(w.t, err)
	p := &wire{ln: ln, target: u.Host, conns: map[net.Conn]bool{}}
	go p.serve()
	w.t.Cleanup(func() { _ = ln.Close(); p.cut() })
	return p
}

func (p *wire) url(w *world) string {
	u, _ := url.Parse(w.url)
	u.Host = p.ln.Addr().String()
	return u.String()
}

func (p *wire) serve() {
	for {
		c, err := p.ln.Accept()
		if err != nil {
			return
		}
		if p.mode.Load() == wireDown {
			_ = c.Close()
			continue
		}
		p.track(c)
		go func() {
			for p.mode.Load() == wireFrozen {
				time.Sleep(20 * time.Millisecond)
			}
			up, err := net.Dial("tcp", p.target)
			if err != nil {
				p.drop(c)
				return
			}
			p.track(up)
			go p.pump(c, up)
			p.pump(up, c)
		}()
	}
}

func (p *wire) pump(dst, src net.Conn) {
	buf := make([]byte, 32<<10)
	for {
		n, err := src.Read(buf)
		for p.mode.Load() == wireFrozen {
			time.Sleep(20 * time.Millisecond)
		}
		if n > 0 {
			if _, werr := dst.Write(buf[:n]); werr != nil {
				err = werr
			}
		}
		if err != nil {
			p.drop(dst)
			p.drop(src)
			return
		}
	}
}

func (p *wire) track(c net.Conn) { p.mu.Lock(); p.conns[c] = true; p.mu.Unlock() }
func (p *wire) drop(c net.Conn)  { p.mu.Lock(); delete(p.conns, c); p.mu.Unlock(); _ = c.Close() }

// cut closes every open connection.
func (p *wire) cut() {
	p.mu.Lock()
	defer p.mu.Unlock()
	for c := range p.conns {
		_ = c.Close()
	}
	clear(p.conns)
}

func (p *wire) down()   { p.mode.Store(wireDown); p.cut() }
func (p *wire) up()     { p.mode.Store(wireUp) }
func (p *wire) freeze() { p.mode.Store(wireFrozen) }

// node is one API process.
type node struct {
	w    *world
	cmd  *exec.Cmd
	base string
	log  *syncBuffer
	done chan struct{} // closed when the process has ended
	old  bool          // the version in production
}

type syncBuffer struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (s *syncBuffer) Write(p []byte) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.b.Write(p)
}
func (s *syncBuffer) String() string { s.mu.Lock(); defer s.mu.Unlock(); return s.b.String() }

func freePort(t *testing.T) string {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	defer ln.Close()
	_, port, _ := net.SplitHostPort(ln.Addr().String())
	return port
}

var uploads = sync.OnceValue(func() string { dir, _ := os.MkdirTemp("", "mitlist-faults-up-"); return dir })

// launch starts a node on dbURL without waiting for it to serve.
func (w *world) launch(dbURL string, env ...string) *node {
	w.t.Helper()
	bin, err := apiBinary()
	require.NoError(w.t, err)
	return w.launchBinary(bin, dbURL, env...)
}

// launchBinary is launch for a given build of the API.
func (w *world) launchBinary(bin, dbURL string, env ...string) *node {
	w.t.Helper()
	port := freePort(w.t)
	n := &node{w: w, base: "http://127.0.0.1:" + port, log: &syncBuffer{}, done: make(chan struct{})}
	n.cmd = exec.Command(bin)
	n.cmd.Env = append([]string{
		"PATH=" + os.Getenv("PATH"), "HOME=" + os.Getenv("HOME"),
		"DATABASE_URL=" + dbURL, "PORT=" + port, "ENVIRONMENT=development", "LOG_LEVEL=WARNING",
		"SECRET_KEY=faults-secret-key-min-32-chars-long!!!", "SESSION_SECRET_KEY=faults-session-key-min-32-chars-long!",
		"GUEST_AUTH_ENABLED=true", "GUEST_CREATE_IP_HOURLY_LIMIT=0", "GUEST_CREATE_DEVICE_DAILY_LIMIT=0",
		"PASSWORD_AUTH_ENABLED=true", "TRUSTED_PROXIES=127.0.0.1", "STORAGE_LOCAL_PATH=" + uploads(),
		"PUBLIC_API_URL=" + n.base, "ADMIN_USER=faults", "ADMIN_PASS=faults",
	}, env...)
	n.cmd.Stdout, n.cmd.Stderr = n.log, n.log
	require.NoError(w.t, n.cmd.Start())
	go func() { _ = n.cmd.Wait(); close(n.done) }()
	w.t.Cleanup(func() {
		n.kill()
		if w.t.Failed() {
			lines := strings.Split(strings.TrimSpace(n.log.String()), "\n")
			w.t.Logf("node %s, last log lines:\n%s", port, strings.Join(lines[max(0, len(lines)-15):], "\n"))
		}
	})
	return n
}

// start launches a node and waits until it is ready.
func (w *world) start(dbURL string, env ...string) *node {
	w.t.Helper()
	n := w.launch(dbURL, env...)
	n.waitReady(90 * time.Second)
	return n
}

func (n *node) waitReady(limit time.Duration) {
	n.w.t.Helper()
	deadline := time.Now().Add(limit)
	for time.Now().Before(deadline) {
		select {
		case <-n.done:
			n.w.t.Fatalf("node ended while starting: %s", tail(n.log.String()))
		default:
		}
		if res, err := http.Get(n.base + "/readyz"); err == nil {
			_ = res.Body.Close()
			if res.StatusCode == 200 {
				return
			}
		}
		time.Sleep(50 * time.Millisecond)
	}
	n.w.t.Fatalf("node not ready after %s: %s", limit, tail(n.log.String()))
}

func tail(s string) string { return s[max(0, len(s)-3000):] }

func (n *node) alive() bool {
	select {
	case <-n.done:
		return false
	default:
		return true
	}
}

func (n *node) kill() { _ = n.cmd.Process.Kill(); <-n.done }

// term asks the node to stop and returns how long it took.
func (n *node) term(limit time.Duration) time.Duration {
	n.w.t.Helper()
	start := time.Now()
	require.NoError(n.w.t, n.cmd.Process.Signal(syscall.SIGTERM))
	select {
	case <-n.done:
	case <-time.After(limit):
		n.w.t.Fatalf("node still running %s after SIGTERM", limit)
	}
	return time.Since(start)
}

// goroutines reads the node's goroutine count.
func (n *node) goroutines() int {
	req, _ := http.NewRequest("GET", n.base+"/debug/pprof/goroutine?debug=1", nil)
	req.SetBasicAuth("faults", "faults")
	res, err := http.DefaultClient.Do(req)
	require.NoError(n.w.t, err)
	defer res.Body.Close()
	var count int
	_, err = fmt.Fscanf(res.Body, "goroutine profile: total %d", &count)
	require.NoError(n.w.t, err)
	return count
}

// phone is one signed-in person's app.
type phone struct {
	t       *testing.T
	id      string
	token   string
	refresh string
	ip      string
	roams   bool     // a new address for each request, past the limits per address
	seen    sync.Map // status -> *atomic.Int64
}

var phoneCount atomic.Int32

var client = &http.Client{
	Timeout:   30 * time.Second, // the app's own (ApiConfig.requestTimeout)
	Transport: &http.Transport{MaxIdleConnsPerHost: 200},
}

func (w *world) phone(n *node) *phone {
	w.t.Helper()
	c := phoneCount.Add(1)
	p := &phone{t: w.t, ip: fmt.Sprintf("10.9.%d.%d", c/250, c%250+1)}
	r := p.do(n, "POST", "/auth/guest", "", map[string]any{"first_name": fmt.Sprintf("P%d", c)})
	require.Equal(w.t, 201, r.status, "%s", r.body)
	var s struct {
		AccessToken  string `json:"access_token"`
		RefreshToken string `json:"refresh_token"`
		User         struct {
			ID string `json:"id"`
		} `json:"user"`
	}
	require.NoError(w.t, json.Unmarshal(r.body, &s))
	require.NotEmpty(w.t, s.AccessToken, "%s", r.body)
	p.id, p.token, p.refresh = s.User.ID, s.AccessToken, s.RefreshToken
	return p
}

type answer struct {
	status int // 0: no answer at all
	header http.Header
	body   []byte
	err    error
}

func (a answer) field(name string) string {
	var v map[string]any
	_ = json.Unmarshal(a.body, &v)
	s, _ := v[name].(string)
	return s
}

func (p *phone) do(n *node, method, path, key string, body any) answer {
	var raw io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		require.NoError(p.t, err)
		raw = bytes.NewReader(b)
	}
	req, err := http.NewRequest(method, n.base+"/api/v1"+path, raw)
	require.NoError(p.t, err)
	req.Header.Set("Content-Type", "application/json")
	ip := p.ip
	if p.roams {
		c := phoneCount.Add(1)
		ip = fmt.Sprintf("10.%d.%d.%d", 10+c/62500, c/250%250, c%250+1)
	}
	req.Header.Set("X-Forwarded-For", ip)
	if p.token != "" {
		req.Header.Set("Authorization", "Bearer "+p.token)
	}
	if key != "" {
		req.Header.Set("Idempotency-Key", key)
	}
	a := answer{}
	res, err := client.Do(req)
	if err != nil {
		a.err = err
	} else {
		defer res.Body.Close()
		a.status, a.header = res.StatusCode, res.Header
		if a.body, a.err = io.ReadAll(res.Body); a.err != nil {
			a.status = 0
		}
	}
	c, _ := p.seen.LoadOrStore(a.status, &atomic.Int64{})
	c.(*atomic.Int64).Add(1)
	return a
}

// must is do for a request that has to work.
func (p *phone) must(n *node, method, path string, body any) answer {
	p.t.Helper()
	a := p.do(n, method, path, uuid.NewString(), body)
	require.Less(p.t, a.status, 300, "%s %s: %s %v", method, path, a.body, a.err)
	require.NotZero(p.t, a.status, "%s %s: %v", method, path, a.err)
	return a
}

// verdict is what the app's outbox makes of an answer
// (outbox_error_classifier.dart).
type verdict int

const (
	applied  verdict = iota
	tryLater         // costs the change nothing
	strike           // ten of these and the app gives the change up
	refused          // the change is lost to the person
)

func judge(a answer) verdict {
	switch {
	case a.status == 0, a.status == 401, a.status == 408, a.status == 429,
		a.status == 502, a.status == 503, a.status == 504,
		a.status == 409 && a.header.Get("Retry-After") != "":
		return tryLater
	case a.status < 300:
		return applied
	case a.status >= 500:
		return strike
	default:
		return refused
	}
}

// outbox sends one change the way the app does: the same key until a node
// takes it, giving up after ten strikes. It reports whether it was applied.
func (p *phone) outbox(nodes func() *node, method, path string, body any, limit time.Duration) (answer, error) {
	key := uuid.NewString()
	strikes := 0
	deadline := time.Now().Add(limit)
	for try := 0; ; try++ {
		start := time.Now()
		a := p.do(nodes(), method, path, key, body)
		if took := time.Since(start); took > 3*time.Second {
			p.t.Logf("%s %s answered %d after %s", method, path, a.status, took.Round(time.Millisecond))
		}
		switch judge(a) {
		case applied:
			return a, nil
		case refused:
			return a, fmt.Errorf("refused with %d %s", a.status, a.body)
		case strike:
			if strikes++; strikes == 10 {
				return a, fmt.Errorf("given up after 10 answers of %d %s", a.status, a.body)
			}
		}
		if time.Now().After(deadline) {
			return a, fmt.Errorf("not applied within %s, last %d %s %v", limit, a.status, a.body, a.err)
		}
		time.Sleep(time.Duration(50+50*min(try, 10)) * time.Millisecond)
	}
}

func (p *phone) count(status int) int64 {
	if c, ok := p.seen.Load(status); ok {
		return c.(*atomic.Int64).Load()
	}
	return 0
}

// home is a household with its people and one list.
type home struct {
	group, list string
	people      []*phone
}

func (w *world) home(n *node, size int) *home {
	w.t.Helper()
	h := &home{people: []*phone{w.phone(n)}}
	first := h.people[0]
	h.group = first.must(n, "POST", "/groups", map[string]any{"name": "Home", "currency": "EUR", "time_zone": "Europe/Amsterdam"}).field("id")
	code := first.must(n, "POST", "/groups/"+h.group+"/members", map[string]any{"role": "member"}).field("code")
	for range size - 1 {
		p := w.phone(n)
		p.must(n, "POST", "/groups/join", map[string]any{"code": code})
		h.people = append(h.people, p)
	}
	h.list = first.must(n, "POST", "/lists", map[string]any{"group_id": h.group, "name": "Groceries", "type": "shopping"}).field("id")
	return h
}

func (h *home) expense(payer *phone, cents int, what string) map[string]any {
	splits := make([]map[string]any, len(h.people))
	for i, p := range h.people {
		splits[i] = map[string]any{"user_id": p.id}
	}
	return map[string]any{
		"group_id": h.group, "payer_id": payer.id, "amount": cents, "description": what, "currency": "EUR",
		"date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal", "splits": splits,
	}
}

// moneyAddsUp checks every household's books: each expense's shares sum to
// the expense, none is left without shares, and none counts for a household
// other than its own.
func (w *world) moneyAddsUp() {
	w.t.Helper()
	require.Zero(w.t, w.one(`SELECT count(*) FROM (
		SELECT e.id FROM expenses e LEFT JOIN splits s ON s.expense_id = e.id
		GROUP BY e.id, e.base_amount HAVING COALESCE(SUM(s.amount), -1) <> e.base_amount) bad`), "expenses whose shares do not add up")
	require.Zero(w.t, w.one(`SELECT count(*) FROM splits s JOIN expenses e ON e.id = s.expense_id WHERE s.group_id IS DISTINCT FROM e.group_id`))
}

// stream is one app's live connection.
type stream struct {
	cancel context.CancelFunc
	ended  chan struct{}
	status int
	mu     sync.Mutex
	ids    []string
	cursor string
	bare   int // list item events without an id: the node could not store them at once
}

func (p *phone) listen(n *node, group, after string) *stream {
	p.t.Helper()
	s, err := p.connect(n, group, after)
	require.NoError(p.t, err)
	return s
}

// tryListen is listen when the node may be gone or not take the stream: nil
// then, with what it answered.
func (p *phone) tryListen(n *node, group, after string) (*stream, int) {
	s, err := p.connect(n, group, after)
	if err != nil {
		return nil, 0
	}
	if s.status != 200 {
		s.cancel()
		return nil, s.status
	}
	return s, s.status
}

func (p *phone) connect(n *node, group, after string) (*stream, error) {
	ctx, cancel := context.WithCancel(context.Background())
	req, err := http.NewRequestWithContext(ctx, "GET", n.base+"/api/v1/events?presence=delta&group_id="+group, nil)
	if err != nil {
		cancel()
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+p.token)
	req.Header.Set("X-Forwarded-For", p.ip)
	if after != "" {
		req.Header.Set("Last-Event-ID", after)
	}
	s := &stream{cancel: cancel, ended: make(chan struct{})}
	res, err := (&http.Client{}).Do(req)
	if err != nil {
		cancel()
		return nil, err
	}
	s.status = res.StatusCode
	if res.StatusCode != 200 {
		_ = res.Body.Close()
		close(s.ended)
		return s, nil
	}
	go func() {
		defer close(s.ended)
		defer res.Body.Close()
		sc := bufio.NewScanner(res.Body)
		sc.Buffer(nil, 1<<20)
		id := ""
		for sc.Scan() {
			line := sc.Text()
			switch {
			case line == "":
				id = ""
			case strings.HasPrefix(line, "id: "):
				id = line[4:]
				s.mu.Lock()
				s.cursor = id
				s.mu.Unlock()
			case strings.HasPrefix(line, "data: "):
				var ev struct{ Type string }
				_ = json.Unmarshal([]byte(line[6:]), &ev)
				s.mu.Lock()
				if id != "" {
					s.ids = append(s.ids, id)
				} else if strings.HasPrefix(ev.Type, "list:item") {
					s.bare++
				}
				s.mu.Unlock()
			}
		}
	}()
	return s, nil
}

func (s *stream) got() []string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([]string(nil), s.ids...)
}

func (s *stream) unnumbered() int { s.mu.Lock(); defer s.mu.Unlock(); return s.bare }

func (s *stream) last() string { s.mu.Lock(); defer s.mu.Unlock(); return s.cursor }

func eventually(t *testing.T, limit time.Duration, what string, ok func() bool) {
	t.Helper()
	deadline := time.Now().Add(limit)
	for !ok() {
		if time.Now().After(deadline) {
			t.Fatalf("not within %s: %s", limit, what)
		}
		time.Sleep(50 * time.Millisecond)
	}
}
