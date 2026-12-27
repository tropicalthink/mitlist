package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/rand"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/internal/scaledata"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// How many people fit on a small machine (plans/074). The API runs as it
// ships, in a container of one core and 512 MB, beside a Postgres container
// of one core and 1 GB (scripts/people.sh starts that one), and people open
// their app, look around, tick, add and leave while others do the same.
//
//	scripts/people.sh                          the whole ramp
//	MITLIST_PEOPLE_OPENING=1 scripts/people.sh what opening the app and a housemate's tick ask for
//	MITLIST_PEOPLE=300,600 scripts/people.sh   these many at once
//	MITLIST_PEOPLE_COST=1 scripts/people.sh    CPU, WAL and bytes per request
//	MITLIST_PEOPLE_IDLE=1 scripts/people.sh    what nobody and a thousand open apps cost
//
//	MITLIST_PEOPLE_API   an API binary to run instead of this checkout's
//	MITLIST_PEOPLE_FOR   how long each step is measured (default 60s)
//	MITLIST_PEOPLE_ENV   settings for the API, "GOGC=200 LOG_LEVEL=WARN"
//	MITLIST_PEOPLE_APP   "old": people with the app from before /reads and
//	                     events that say what changed
//
// A person's day, the model's assumptions in one place. They come from what
// the app does (which requests an open sends is read from its code), not from
// measured people: compare builds with each other, not with production.
const (
	opensADay = 4               // times a person opens the app
	visit     = 3 * time.Minute // how long it stays open, on average
	// peak is how much busier the busiest hour is than the day's average.
	peak = 2.5
	// widgetsADay is how often a phone's widgets ask, over all people (one in
	// three has any).
	widgetsADay = 4
)

// peopleADay is how many people a day at most `at` at once stand for.
func peopleADay(at int) int {
	return int(float64(at) * (24 * time.Hour).Hours() / (opensADay * visit.Hours() * peak))
}

const (
	boxCPUs   = "1"
	boxMemory = "512m"
	boxName   = "mitlist-people-api"
)

// box is one container and what it has used.
type box struct{ dir string }

func boxOf(t testing.TB, name string) box {
	t.Helper()
	id, err := exec.Command("docker", "inspect", "-f", "{{.Id}}", name).Output()
	require.NoError(t, err, "container %s", name)
	dir := "/sys/fs/cgroup/system.slice/docker-" + strings.TrimSpace(string(id)) + ".scope"
	_, err = os.Stat(dir)
	require.NoError(t, err)
	return box{dir}
}

func (b box) stat(file, key string) float64 {
	raw, _ := os.ReadFile(filepath.Join(b.dir, file))
	for line := range strings.Lines(string(raw)) {
		if k, v, ok := strings.Cut(strings.TrimSpace(line), " "); ok && k == key {
			n, _ := strconv.ParseFloat(v, 64)
			return n
		}
	}
	return 0
}

// cpu is the seconds of a core used so far.
func (b box) cpu() float64 { return b.stat("cpu.stat", "usage_usec") / 1e6 }

// memory is what the processes hold themselves, in MB, without file cache.
func (b box) memory() float64 {
	return (b.stat("memory.stat", "anon") + b.stat("memory.stat", "kernel")) / (1 << 20)
}

func dockerIP(t testing.TB, name string) string {
	t.Helper()
	out, err := exec.Command("docker", "inspect", "-f", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", name).Output()
	require.NoError(t, err)
	return strings.TrimSpace(string(out))
}

// town is the API in its box, the database and the people.
type town struct {
	spins    []float64 // see slowness
	t        testing.TB
	base     string
	api, pg  box
	pool     *pgxpool.Pool
	cnt      *container.Container
	client   *http.Client
	people   []*resident
	openers  chan *resident // whose phones had the app open earlier today
	mu       sync.Mutex
	times    map[string][]time.Duration
	when     map[string][]time.Duration // since `since`, of each of times
	since    time.Time
	failed   map[string]int
	bytes    atomic.Int64
	online   atomic.Int64
	measured atomic.Bool
}

// resident is one person and their phone.
type resident struct {
	id             uuid.UUID
	group          string
	lists          []string
	addr           string
	client         string
	access, renews string
	busy           atomic.Bool
	items          []string // on lists[0], from the last answer
	app            phone
}

func newTown(t *testing.T) *town {
	t.Helper()
	pgName := os.Getenv("MITLIST_PEOPLE_PG")
	if pgName == "" {
		t.Skip("run scripts/people.sh")
	}
	dbURL := speedURL(t)
	cfg := speedConfig(t, dbURL)
	cfg.TokenIssuer, cfg.TokenAudience = "mitlist", "mitlist-api"
	pool, err := db.New(cfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	bin := os.Getenv("MITLIST_PEOPLE_API")
	if bin == "" {
		bin = filepath.Join(t.TempDir(), "mitlist-api")
		build := exec.Command("go", "build", "-trimpath", "-ldflags=-s -w", "-o", bin, ".")
		build.Env = append(os.Environ(), "CGO_ENABLED=0")
		out, err := build.CombinedOutput()
		require.NoError(t, err, "%s", out)
	}
	bin, err = filepath.Abs(bin)
	require.NoError(t, err)
	inside, err := url.Parse(dbURL)
	require.NoError(t, err)
	inside.Host = dockerIP(t, pgName) + ":5432"
	_ = exec.Command("docker", "rm", "-f", boxName).Run()
	args := []string{"run", "-d", "--name", boxName, "--cpus", boxCPUs, "--memory", boxMemory, "--memory-swap", boxMemory,
		"--log-driver", "none", "--ulimit", "nofile=65536:65536", "-v", bin + ":/mitlist-api:ro"}
	for k, v := range map[string]string{
		"DATABASE_URL": inside.String(), "SECRET_KEY": cfg.SecretKey, "SESSION_SECRET_KEY": cfg.SessionSecretKey,
		"ENVIRONMENT": "production", "FRONTEND_URL": "http://mitlist.test", "PUBLIC_API_URL": "http://mitlist.test",
		"RUN_MIGRATIONS_ON_STARTUP": "false", "TRUSTED_PROXIES": "172.16.0.0/12", "GUEST_AUTH_ENABLED": "true",
		"PASSWORD_AUTH_ENABLED": "true", "ADMIN_USER": "people", "ADMIN_PASS": "people",
		"ONBOARDING_EMAILS_ENABLED": "false", "REENGAGEMENT_EMAILS_ENABLED": "false",
	} {
		args = append(args, "-e", k+"="+v)
	}
	for _, setting := range strings.Fields(os.Getenv("MITLIST_PEOPLE_ENV")) {
		args = append(args, "-e", setting)
	}
	out, err := exec.Command("docker", append(args, "alpine:3.24", "/mitlist-api")...).CombinedOutput()
	require.NoError(t, err, "%s", out)
	t.Cleanup(func() { _ = exec.Command("docker", "rm", "-f", boxName).Run() })

	w := &town{
		t: t, base: "http://" + dockerIP(t, boxName) + ":8000", api: boxOf(t, boxName), pg: boxOf(t, pgName), pool: pool,
		cnt:   container.New(cfg, pool, logger.New("test", logger.WithLevel("error"))),
		times: map[string][]time.Duration{}, failed: map[string]int{},
		client: &http.Client{Timeout: 30 * time.Second, Transport: &http.Transport{
			MaxIdleConns: 4000, MaxIdleConnsPerHost: 4000, IdleConnTimeout: 20 * time.Second,
		}},
	}
	t.Cleanup(w.cnt.SSEHub().Close)
	for i := 0; ; i++ {
		res, err := w.client.Get(w.base + "/readyz")
		if err == nil {
			res.Body.Close()
			if res.StatusCode == http.StatusOK {
				break
			}
		}
		require.Less(t, i, 100, "the API did not start")
		time.Sleep(100 * time.Millisecond)
	}
	return w
}

// settle gives everyone in the crowd's households a phone that is signed in.
func (w *town) settle(households int) {
	jobs := make(chan *resident)
	var wg sync.WaitGroup
	for range 16 {
		wg.Go(func() {
			for p := range jobs {
				var err error
				p.access, p.renews, err = w.cnt.JWT().GenerateTokenPair(p.id.String(), nil)
				if err != nil {
					w.t.Error(err)
				}
			}
		})
	}
	for n := range households {
		for k := range 2 {
			p := &resident{
				id: scaledata.ID(1, 1000000+2*n+k), group: scaledata.ID(2, 10000+n).String(), client: uuid.NewString(),
				addr: fmt.Sprintf("10.%d.%d.%d", n>>8, n&255, 1+k),
				app:  phone{marks: map[string]string{}, lines: map[string]map[string]int64{}},
			}
			for l := range 3 {
				p.lists = append(p.lists, scaledata.ID(3, 10000000+3*n+l).String())
			}
			w.people = append(w.people, p)
			jobs <- p
		}
	}
	close(jobs)
	wg.Wait()
	rand.Shuffle(len(w.people), func(i, j int) { w.people[i], w.people[j] = w.people[j], w.people[i] })
}

func (w *town) note(name string, took time.Duration, problem string) {
	if !w.measured.Load() {
		return
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	w.times[name] = append(w.times[name], took)
	w.when[name] = append(w.when[name], time.Since(w.since))
	if problem != "" {
		w.failed[name+": "+problem]++
	}
}

func (p *resident) headers(req *http.Request) {
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Forwarded-For", p.addr)
	req.Header.Set("User-Agent", "Dart/3.6 (dart:io)")
	if p.access != "" {
		req.Header.Set("Authorization", "Bearer "+p.access)
	}
	if req.Method != http.MethodGet && !strings.HasSuffix(req.URL.Path, "/reads") {
		req.Header.Set("Idempotency-Key", uuid.NewString())
	}
	if req.Method != http.MethodGet || !oldApp {
		req.Header.Set("X-Mitlist-Client-Id", p.client)
	}
}

// ask sends p's request under name (its route) and returns the answer.
func (w *town) ask(p *resident, name, path string, body any) []byte {
	method, _, _ := strings.Cut(name, " ")
	var raw []byte
	if body != nil {
		raw, _ = json.Marshal(body)
	}
	req, _ := http.NewRequest(method, w.base+v1+path, bytes.NewReader(raw))
	p.headers(req)
	start := time.Now()
	res, err := w.client.Do(req)
	if err != nil {
		w.note(name, time.Since(start), errors.Unwrap(err).Error())
		return nil
	}
	out, err := io.ReadAll(res.Body)
	res.Body.Close()
	took := time.Since(start)
	problem := ""
	if err != nil {
		problem = err.Error()
	} else if res.StatusCode >= 400 {
		problem = strconv.Itoa(res.StatusCode) + " " + trunc(out)
	}
	w.note(name, took, problem)
	w.bytes.Add(int64(len(out)))
	if problem != "" {
		return nil
	}
	return out
}

// peopleHomeInclude is what Home asks of the feed.
const peopleHomeInclude = "&include=member_left,member_merge,household,expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created,grouped,entries"

type peopleRequest struct {
	name, path string
	body       any
}

// opening is what the app asks when it is opened: first who it is, then all
// that Home and the first refresh of the open household read
// (frontend/lib/app.dart, initial_sync_provider.dart, household_hub_screen.dart).
func (p *resident) opening() (first, then []peopleRequest) {
	g := "?group_id=" + p.group
	today := time.Now().Format("2006-01-02")
	get := func(route, path string) peopleRequest { return peopleRequest{"GET " + route, path, nil} }
	first = []peopleRequest{
		{"POST /auth/token/refresh", "/auth/token/refresh", map[string]any{"refresh_token": p.renews}},
		get("/groups", "/groups?limit=50&offset=0"),
	}
	then = []peopleRequest{
		get("/oauth/providers", "/oauth/providers"),
		get("/auth/me", "/auth/me"),
		get("/groups/{id}/home", "/groups/"+p.group+"/home?date="+today+peopleHomeInclude),
		get("/lists", "/lists"+g+page),
		get("/chores/current", "/chores/current"+g+"&limit=100&offset=0&due_soon_days=7&include=handoffs,plan"),
		get("/expenses", "/expenses"+g+page),
		get("/finance/summary", "/finance/summary"+g),
		get("/finance/settlements", "/finance/settlements"+g+page),
		get("/recurring-expenses", "/recurring-expenses"+g+page),
		get("/pinwall/posts", "/pinwall/posts"+g+page),
		get("/groups/{id}/members", "/groups/"+p.group+"/members?include_former=true"),
		get("/groups/{id}/claims", "/groups/"+p.group+"/claims"),
		get("/activity", "/activity"+g+"&limit=50&include=household,member_merge,member_left,member_away,household_only"),
		get("/notifications/unread-count", "/notifications/unread-count"),
		get("/billing/status", "/billing/status"),
		get("/groups/{groupID}/grocery/graph", "/groups/"+p.group+"/grocery/graph?since_version=1"),
		get("/widget/snapshot", "/widget/snapshot"),
	}
	for _, l := range p.lists {
		then = append(then, get("/lists/{id}/items", "/lists/"+l+"/items?limit=500&offset=0"))
	}
	return first, then
}

// tabs are the other pages someone may look at.
func (p *resident) tabs() []peopleRequest {
	g := "?group_id=" + p.group
	now := time.Now()
	return []peopleRequest{
		{"GET /calendar", "/calendar?" + thisMonth(p.group), nil},
		{"GET /recipes", "/recipes" + g + page, nil},
		{"GET /meal-plans", "/meal-plans" + g + "&from=" + now.Format("2006-01-02") + "&to=" + now.AddDate(0, 0, 7).Format("2006-01-02") + "&include=entries", nil},
		{"GET /expenses", "/expenses" + g + page, nil},
		{"GET /chores/current", "/chores/current" + g + "&limit=100&offset=0&due_soon_days=7&include=handoffs,plan", nil},
		{"GET /notifications", "/notifications?limit=50&offset=0", nil},
	}
}

func (w *town) send(p *resident, r peopleRequest) []byte { return w.ask(p, r.name, r.path, r.body) }

// together sends requests as a phone does, six at a time.
func (w *town) together(p *resident, all []peopleRequest) {
	var wg sync.WaitGroup
	line := make(chan peopleRequest)
	for range 6 {
		wg.Go(func() {
			for r := range line {
				w.send(p, r)
			}
		})
	}
	for _, r := range all {
		line <- r
	}
	close(line)
	wg.Wait()
}

func (w *town) open(p *resident) {
	first, then := p.opening()
	if out := w.send(p, first[0]); out != nil {
		var pair struct {
			Access  string `json:"access_token"`
			Refresh string `json:"refresh_token"`
		}
		if json.Unmarshal(out, &pair) == nil && pair.Access != "" {
			p.access, p.renews = pair.Access, pair.Refresh
		}
	}
	if !oldApp {
		w.openGathered(p)
		return
	}
	w.send(p, first[1])
	w.together(p, then)
}

// live holds p's stream until ctx ends, and reads again what a housemate
// changed, as the app does.
// heard, if any, is told of each frame's size.
func (w *town) live(ctx context.Context, p *resident, open chan<- struct{}, heard func(bytes int)) {
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, w.base+v1+"/events?group_id="+p.group+"&presence=delta", nil)
	p.headers(req)
	transport := &http.Transport{DisableCompression: true, ReadBufferSize: 1024, WriteBufferSize: 1024}
	defer transport.CloseIdleConnections()
	start := time.Now()
	res, err := transport.RoundTrip(req)
	if err != nil {
		if ctx.Err() == nil {
			w.note("GET /events", time.Since(start), err.Error())
		}
		close(open)
		return
	}
	defer res.Body.Close()
	problem := ""
	if res.StatusCode != http.StatusOK {
		problem = strconv.Itoa(res.StatusCode)
	}
	w.note("GET /events", time.Since(start), problem)
	w.online.Add(1)
	defer w.online.Add(-1)
	close(open)
	lines := bufio.NewReaderSize(res.Body, 512)
	g := "?group_id=" + p.group
	var again sync.Map // what waits to be read again, a second after the news
	// What is read again together, in the new app.
	var mu sync.Mutex
	var soon []peopleRequest
	for {
		line, err := lines.ReadString('\n')
		if err != nil {
			if ctx.Err() == nil {
				w.note("a stream broke", 0, err.Error())
			}
			return
		}
		data, ok := strings.CutPrefix(line, "data: ")
		if !ok {
			continue
		}
		var event struct {
			Type    string    `json:"type"`
			Time    time.Time `json:"time"`
			Payload struct {
				ListID   string `json:"list_id"`
				ClientID string `json:"client_id"`
			} `json:"payload"`
			Contents json.RawMessage `json:"contents"`
		}
		if heard != nil {
			heard(len(line))
		}
		if json.Unmarshal([]byte(data), &event) != nil || event.Payload.ClientID == p.client {
			continue
		}
		var reads []peopleRequest
		switch kind, _, _ := strings.Cut(event.Type, ":"); kind {
		case "list":
			w.note("a housemate's change arrives", time.Since(event.Time), "")
			if p.told(event.Payload.ListID, event.Contents) {
				continue
			}
			reads = []peopleRequest{{"GET /lists/{id}/items", "/lists/" + event.Payload.ListID + "/items?limit=500&offset=0", nil}, {"GET /lists", "/lists" + g + page, nil}}
		case "expense", "settlement":
			reads = []peopleRequest{{"GET /expenses", "/expenses" + g + page, nil}, {"GET /finance/summary", "/finance/summary" + g, nil}}
		case "chore":
			reads = []peopleRequest{{"GET /chores/current", "/chores/current" + g + "&limit=100&offset=0&due_soon_days=7&include=handoffs,plan", nil}}
		case "notification":
			reads = []peopleRequest{{"GET /notifications/unread-count", "/notifications/unread-count", nil}}
		}
		if !oldApp {
			mu.Lock()
			if len(soon) == 0 && len(reads) > 0 {
				time.AfterFunc(time.Second, func() {
					mu.Lock()
					all := soon
					soon = nil
					mu.Unlock()
					if ctx.Err() == nil {
						w.read(p, all...)
					}
				})
			}
			for _, r := range reads {
				if !slices.ContainsFunc(soon, func(s peopleRequest) bool { return s.path == r.path }) {
					soon = append(soon, r)
				}
			}
			mu.Unlock()
			continue
		}
		for _, r := range reads {
			if _, waits := again.LoadOrStore(r.path, true); !waits {
				time.AfterFunc(time.Second, func() {
					again.Delete(r.path)
					if ctx.Err() == nil {
						w.send(p, r)
					}
				})
			}
		}
	}
}

// change is one thing someone does while the app is open.
func (w *town) change(p *resident) {
	l := p.lists[0]
	items := "/lists/" + l + "/items"
	switch x := rand.Float64(); {
	case x < 0.62: // the list: what a visit to it gathered, in one request
		if look := len(p.items) == 0 || rand.Float64() < 0.3; look && !oldApp {
			w.read(p, peopleRequest{"GET /lists/{id}/items", items + "?limit=500&offset=0", nil})
			p.items = p.app.on(l)
		} else if look {
			var rows []struct {
				ID string `json:"id"`
			}
			_ = json.Unmarshal(w.ask(p, "GET /lists/{id}/items", items+"?limit=500&offset=0", nil), &rows)
			p.items = p.items[:0]
			for _, row := range rows {
				p.items = append(p.items, row.ID)
			}
		}
		var ops []map[string]any
		for range 1 + rand.Intn(8) {
			op := map[string]any{"method": "POST", "path": items, "idempotency_key": uuid.NewString(),
				"body": map[string]any{"name": "thing " + uuid.NewString()[:6], "quantity": 1}}
			if len(p.items) > 0 && rand.Float64() < 0.6 {
				i := rand.Intn(len(p.items))
				op = map[string]any{"method": "PATCH", "path": items + "/" + p.items[i], "idempotency_key": uuid.NewString(),
					"body": map[string]any{"checked": rand.Intn(2) == 0}}
				p.items = slices.Delete(p.items, i, i+1)
			}
			ops = append(ops, op)
		}
		var done struct {
			Results []struct {
				Body lineNow `json:"body"`
			} `json:"results"`
		}
		if json.Unmarshal(w.ask(p, "POST /lists/ops", "/lists/ops", map[string]any{"ops": ops}), &done) == nil && !oldApp {
			for _, r := range done.Results {
				p.app.keep(r.Body)
			}
		}
	case x < 0.68:
		w.ask(p, "POST /expenses", "/expenses", map[string]any{
			"group_id": p.group, "payer_id": p.id.String(), "amount": 1000 + rand.Intn(4000), "description": "groceries", "currency": "EUR",
			"date": time.Now().UTC().Format(time.RFC3339), "category": "groceries", "split_mode": "equal",
			"splits": []map[string]any{{"user_id": p.id.String()}},
		})
	case x < 0.74:
		var rows []struct {
			ID      string `json:"id"`
			ChoreID string `json:"chore_id"`
		}
		out := w.ask(p, "GET /chores/current", "/chores/current?group_id="+p.group+"&limit=100&offset=0&due_soon_days=7&include=handoffs,plan", nil)
		if json.Unmarshal(out, &rows) == nil && len(rows) > 0 && rows[0].ChoreID != "" {
			w.ask(p, "POST /chores/{id}/complete", "/chores/"+rows[rand.Intn(len(rows))].ChoreID+"/complete", map[string]any{})
		}
	default:
		tabs := p.tabs()
		tab := tabs[rand.Intn(len(tabs))]
		if oldApp {
			w.send(p, tab)
		} else {
			w.read(p, tab)
		}
	}
}

// drop is one opening of the app, from the first request (unless it was open
// already) to closing it.
func (w *town) drop(ctx context.Context, p *resident, isOpen bool) {
	defer p.busy.Store(false)
	stay := time.Duration(rand.ExpFloat64() * float64(visit))
	ctx, cancel := context.WithTimeout(ctx, stay)
	defer cancel()
	open := make(chan struct{})
	var wg sync.WaitGroup
	defer wg.Wait()
	wg.Go(func() { w.live(ctx, p, open, nil) })
	if !isOpen {
		w.open(p)
	}
	<-open
	for {
		select {
		case <-ctx.Done():
			return
		case <-time.After(time.Duration(rand.ExpFloat64() * float64(40*time.Second))):
			w.change(p)
		}
	}
}

// anyone is a person whose phone is in their pocket.
func (w *town) anyone() *resident {
	for {
		p := w.people[rand.Intn(len(w.people))]
		if p.busy.CompareAndSwap(false, true) {
			return p
		}
	}
}

// step is what a number of people at once cost.
type step struct {
	at               int
	seconds          float64
	requests         int
	p50, p95, p99    float64
	usual99          float64 // the middle one of the p99s of each 5 s
	liveP99          float64
	failures         map[string]int
	apiCPU, pgCPU    float64 // seconds of a core per second
	apiMemory, pgMem float64
	wal              float64 // bytes a second
	commits          float64
	bytes            float64
	throttled        float64
	online           int64
	routes           map[string][]time.Duration
}

type pgCounters struct{ wal, commits, notifies float64 }

func (w *town) counters() (c pgCounters) {
	require.NoError(w.t, w.pool.QueryRow(context.Background(), `SELECT pg_wal_lsn_diff(pg_current_wal_insert_lsn(), '0/0')::float8,
		(SELECT xact_commit::float8 FROM pg_stat_database WHERE datname = current_database())`).Scan(&c.wal, &c.commits))
	return c
}

// live at: `at` people at once for d, after half a minute to get going.
func (w *town) run(ctx context.Context, at int, d time.Duration) step {
	ctx, cancel := context.WithCancel(ctx)
	var wg sync.WaitGroup
	defer wg.Wait()
	defer cancel()
	// Those who are there already. Opened over twenty seconds, as nobody
	// opens all of them at once.
	for range at {
		p := w.anyone()
		wait := time.Duration(rand.Int63n(int64(20 * time.Second)))
		wg.Go(func() {
			select {
			case <-time.After(wait):
				w.drop(ctx, p, true)
			case <-ctx.Done():
				p.busy.Store(false)
			}
		})
	}
	often := func(perSecond float64, do func()) {
		wg.Go(func() {
			for {
				select {
				case <-ctx.Done():
					return
				case <-time.After(time.Duration(rand.ExpFloat64() / perSecond * float64(time.Second))):
					wg.Go(do)
				}
			}
		})
	}
	opens := float64(at) / visit.Seconds()
	if !oldApp {
		w.warm(min(int(opens*(30+d.Seconds())), len(w.people)-at-300))
	}
	often(opens, func() {
		select {
		case p := <-w.openers:
			p.later()
			w.drop(ctx, p, false)
		default:
			w.drop(ctx, w.anyone(), false)
		}
	})
	often(opens*widgetsADay/opensADay, func() {
		p := w.people[rand.Intn(len(w.people))]
		w.ask(p, "GET /widget/snapshot", "/widget/snapshot", nil)
	})
	time.Sleep(30 * time.Second)

	w.mu.Lock()
	w.times, w.when, w.failed = map[string][]time.Duration{}, map[string][]time.Duration{}, map[string]int{}
	w.since = time.Now()
	w.mu.Unlock()
	w.bytes.Store(0)
	was, apiWas, pgWas, throttled := w.counters(), w.api.cpu(), w.pg.cpu(), w.api.stat("cpu.stat", "throttled_usec")
	start := time.Now()
	w.measured.Store(true)
	time.Sleep(d)
	w.measured.Store(false)
	s := step{at: at, seconds: time.Since(start).Seconds(), online: w.online.Load()}
	now := w.counters()
	s.apiCPU, s.pgCPU = (w.api.cpu()-apiWas)/s.seconds, (w.pg.cpu()-pgWas)/s.seconds
	s.apiMemory, s.pgMem = w.api.memory(), w.pg.memory()
	s.wal, s.commits = (now.wal-was.wal)/s.seconds, (now.commits-was.commits)/s.seconds
	s.bytes = float64(w.bytes.Load()) / s.seconds
	s.throttled = (w.api.stat("cpu.stat", "throttled_usec") - throttled) / 1e6 / s.seconds
	w.mu.Lock()
	defer w.mu.Unlock()
	s.failures, s.routes = w.failed, w.times
	var all []time.Duration
	slices5 := map[int][]time.Duration{}
	for name, x := range w.times {
		if name == "a housemate's change arrives" {
			s.liveP99 = quantileMs(x, 0.99)
			continue
		}
		all = append(all, x...)
		for i, at := range w.when[name] {
			slices5[int(at/(5*time.Second))] = append(slices5[int(at/(5*time.Second))], x[i])
		}
	}
	s.requests = len(all)
	s.p50, s.p95, s.p99 = quantileMs(all, 0.5), quantileMs(all, 0.95), quantileMs(all, 0.99)
	// The slowest hundredth of the middle five seconds: a laptop that does
	// other things halts everything now and then, and a server that is full
	// is slow in all of them.
	var usual []float64
	for _, x := range slices5 {
		usual = append(usual, quantileMs(x, 0.99))
	}
	slices.Sort(usual)
	if len(usual) > 0 {
		s.usual99 = usual[len(usual)/2]
	}
	return s
}

// TestCrowdSeed makes the database scripts/people.sh starts every run from.
func TestCrowdSeed(t *testing.T) {
	if os.Getenv("MITLIST_PEOPLE_SEED") == "" {
		t.Skip("run scripts/people.sh")
	}
	speedURL(t)
}

func TestCrowd(t *testing.T) {
	ramp := os.Getenv("MITLIST_PEOPLE")
	if ramp == "" {
		t.Skip("run scripts/people.sh")
	}
	long := time.Minute
	if d, err := time.ParseDuration(os.Getenv("MITLIST_PEOPLE_FOR")); err == nil {
		long = d
	}
	w := newTown(t)
	w.settle(scaledata.CrowdSize)
	fmt.Printf("%7s %8s %7s %6s %6s %6s %7s %7s %8s %8s %7s %7s %8s %8s %6s %s\n", "at once", "a day", "req/s", "p50", "p95", "p99", "usual99", "live99", "API core", "PG core", "API MB", "PG MB", "WAL kB/s", "commit/s", "halted", "failures")
	for s := range strings.SplitSeq(ramp, ",") {
		at, err := strconv.Atoi(strings.TrimSpace(s))
		require.NoError(t, err)
		x := w.run(context.Background(), at, long)
		fmt.Printf("%7d %8d %7.0f %6.1f %6.1f %6.1f %7.1f %7.1f %8.2f %8.2f %7.0f %7.0f %8.0f %8.0f %6.2f %v\n", x.at, peopleADay(x.at), float64(x.requests)/x.seconds,
			x.p50, x.p95, x.p99, x.usual99, x.liveP99, x.apiCPU, x.pgCPU, x.apiMemory, x.pgMem, x.wal/1000, x.commits, x.throttled, x.failures)
		if os.Getenv("MITLIST_PEOPLE_ROUTES") != "" {
			w.printRoutes(x)
		}
		w.profile(fmt.Sprintf("at-%d", at))
		if x.usual99 > 400 {
			break
		}
		time.Sleep(3 * time.Second)
	}
}

func (w *town) printRoutes(x step) {
	names := make([]string, 0, len(x.routes))
	for name := range x.routes {
		names = append(names, name)
	}
	sort.Slice(names, func(i, j int) bool { return len(x.routes[names[i]]) > len(x.routes[names[j]]) })
	for _, name := range names {
		r := x.routes[name]
		fmt.Printf("    %-40s %6d %7.1f %7.1f %7.1f\n", name, len(r), quantileMs(r, 0.5), quantileMs(r, 0.95), quantileMs(r, 0.99))
	}
}

// profile keeps the API's heap and goroutines when MITLIST_PEOPLE_PPROF
// names a folder.
func (w *town) profile(name string) {
	dir := os.Getenv("MITLIST_PEOPLE_PPROF")
	if dir == "" {
		return
	}
	for _, kind := range []string{"heap", "allocs", "goroutine", "goroutine?debug=1"} {
		w.fetchProfile(kind, filepath.Join(dir, name+"-"+strings.ReplaceAll(kind, "?debug=1", "-text")))
	}
}

func (w *town) fetchProfile(kind, file string) {
	req, _ := http.NewRequest(http.MethodGet, w.base+"/debug/pprof/"+kind, nil)
	req.SetBasicAuth("people", "people")
	res, err := (&http.Client{Timeout: 2 * time.Minute}).Do(req)
	if err != nil {
		w.t.Log(err)
		return
	}
	defer res.Body.Close()
	out, _ := io.ReadAll(res.Body)
	require.Equal(w.t, http.StatusOK, res.StatusCode, "%s", out)
	require.NoError(w.t, os.WriteFile(file, out, 0o600))
}

// TestCrowdCost sends each everyday request many times and says what one
// costs: CPU in the API and in Postgres, WAL, and bytes on the wire.
func TestCrowdCost(t *testing.T) {
	if os.Getenv("MITLIST_PEOPLE_COST") == "" {
		t.Skip("run MITLIST_PEOPLE_COST=1 scripts/people.sh")
	}
	n := 600
	if v, err := strconv.Atoi(os.Getenv("MITLIST_PEOPLE_COST")); err == nil && v > 1 {
		n = v
	}
	w := newTown(t)
	w.settle(300)
	type costCase struct {
		name string
		make func(p *resident) peopleRequest
	}
	var cases []costCase
	first, then := w.people[0].opening()
	tabs := w.people[0].tabs()
	seen := map[string]bool{}
	for i, r := range slices.Concat(first[1:], then, tabs) {
		if seen[r.name] {
			continue
		}
		seen[r.name] = true
		cases = append(cases, costCase{r.name, func(p *resident) peopleRequest {
			a, b := p.opening()
			return slices.Concat(a[1:], b, p.tabs())[i]
		}})
	}
	one := func(p *resident, i int) map[string]any {
		if i%2 == 0 && len(p.items) > 0 {
			return map[string]any{"method": "PATCH", "path": "/lists/" + p.lists[0] + "/items/" + p.items[rand.Intn(len(p.items))], "idempotency_key": uuid.NewString(), "body": map[string]any{"checked": rand.Intn(2) == 0}}
		}
		return map[string]any{"method": "POST", "path": "/lists/" + p.lists[0] + "/items", "idempotency_key": uuid.NewString(), "body": map[string]any{"name": "thing " + uuid.NewString()[:6], "quantity": 1}}
	}
	for _, p := range w.people {
		var rows []struct {
			ID string `json:"id"`
		}
		_ = json.Unmarshal(w.ask(p, "GET /lists/{id}/items", "/lists/"+p.lists[0]+"/items?limit=500&offset=0", nil), &rows)
		for _, row := range rows {
			p.items = append(p.items, row.ID)
		}
	}
	cases = append(cases,
		costCase{"PATCH tick", func(p *resident) peopleRequest {
			return peopleRequest{"PATCH /lists/{id}/items/{item_id}", "/lists/" + p.lists[0] + "/items/" + p.items[rand.Intn(len(p.items))], map[string]any{"checked": rand.Intn(2) == 0}}
		}},
		costCase{"POST item", func(p *resident) peopleRequest {
			return peopleRequest{"POST /lists/{id}/items", "/lists/" + p.lists[1] + "/items", map[string]any{"name": "thing " + uuid.NewString()[:6], "quantity": 1}}
		}},
		costCase{"POST /lists/ops (8)", func(p *resident) peopleRequest {
			var ops []map[string]any
			for i := range 8 {
				ops = append(ops, one(p, i))
			}
			return peopleRequest{"POST /lists/ops", "/lists/ops", map[string]any{"ops": ops}}
		}},
		costCase{"POST /expenses", func(p *resident) peopleRequest {
			return peopleRequest{"POST /expenses", "/expenses", map[string]any{
				"group_id": p.group, "payer_id": p.id.String(), "amount": 1000, "description": "groceries", "currency": "EUR",
				"date": time.Now().UTC().Format(time.RFC3339), "category": "groceries", "split_mode": "equal", "splits": []map[string]any{{"user_id": p.id.String()}}}}
		}},
	)
	burst := func(c costCase, n int) {
		var wg sync.WaitGroup
		var next atomic.Int64
		for range 4 {
			wg.Go(func() {
				for i := int(next.Add(1)); i <= n; i = int(next.Add(1)) {
					w.send(w.people[i%len(w.people)], c.make(w.people[i%len(w.people)]))
				}
			})
		}
		wg.Wait()
	}
	only := os.Getenv("MITLIST_PEOPLE_ONLY")
	if only != "" {
		cases = slices.DeleteFunc(cases, func(c costCase) bool { return !strings.Contains(c.name, only) })
	}
	const rounds = 4
	type cost struct{ api, pg, wal, bytes float64 }
	costs := make([]cost, len(cases))
	times := make([][]time.Duration, len(cases))
	// The laptop does other work beside this, and a core that is shared with
	// it takes longer over the same thing. So each case comes round four
	// times, and is weighed against a fixed piece of work done around it.
	for round := range rounds {
		for i, c := range cases {
			burst(c, n/20)
			w.times, w.when, w.failed = map[string][]time.Duration{}, map[string][]time.Duration{}, map[string]int{}
			w.bytes.Store(0)
			slow := w.slowness()
			time.Sleep(200 * time.Millisecond)
			was, api, pg := w.counters(), w.api.cpu(), w.pg.cpu()
			w.measured.Store(true)
			if dir := os.Getenv("MITLIST_PEOPLE_PPROF"); dir != "" && only != "" && round == 0 {
				go w.fetchProfile("profile?seconds=5", filepath.Join(dir, "cpu"))
				time.Sleep(100 * time.Millisecond)
			}
			burst(c, n/rounds)
			w.measured.Store(false)
			// Housemates are told after the answer: that is part of the cost.
			time.Sleep(200 * time.Millisecond)
			now, apiNow, pgNow := w.counters(), w.api.cpu(), w.pg.cpu()
			slow = (slow + w.slowness()) / 2
			costs[i].api += (apiNow - api) * 1000 / slow
			costs[i].pg += (pgNow - pg) * 1000 / slow
			costs[i].wal += now.wal - was.wal
			costs[i].bytes += float64(w.bytes.Load())
			for _, x := range w.times {
				times[i] = append(times[i], x...)
			}
			require.Empty(t, w.failed, c.name)
		}
	}
	fmt.Printf("%-36s %9s %9s %9s %9s %8s\n", "one request", "API ms", "PG ms", "WAL B", "bytes", "p50 ms")
	sent := float64(n / rounds * rounds)
	for i, c := range cases {
		fmt.Printf("%-36s %9.3f %9.3f %9.0f %9.0f %8.1f\n", c.name, costs[i].api/sent, costs[i].pg/sent, costs[i].wal/sent, costs[i].bytes/sent, quantileMs(times[i], 0.5))
	}
	sort.Float64s(w.spins)
	fmt.Printf("the fixed piece of work took %.1f to %.1f ms\n", w.spins[0]*1000, w.spins[len(w.spins)-1]*1000)
	w.profile("cost")
}

// TestCrowdIdle says what the server costs with nobody there, and what a
// thousand apps cost that are open and do nothing.
func TestCrowdIdle(t *testing.T) {
	if os.Getenv("MITLIST_PEOPLE_IDLE") == "" {
		t.Skip("run MITLIST_PEOPLE_IDLE=1 scripts/people.sh")
	}
	long := 3 * time.Minute
	if d, err := time.ParseDuration(os.Getenv("MITLIST_PEOPLE_FOR")); err == nil {
		long = d
	}
	w := newTown(t)
	streams := 1000
	if v, err := strconv.Atoi(os.Getenv("MITLIST_PEOPLE_IDLE")); err == nil && v > 1 {
		streams = v
	}
	watch := func(what string) (memory float64) {
		time.Sleep(5 * time.Second)
		was, api, pg, start := w.counters(), w.api.cpu(), w.pg.cpu(), time.Now()
		var queries int64
		count := func() (n int64) {
			_ = w.pool.QueryRow(context.Background(), "SELECT COALESCE(sum(calls), 0)::bigint FROM pg_stat_statements").Scan(&n)
			return n
		}
		queries = count()
		time.Sleep(long)
		s := time.Since(start).Seconds()
		now := w.counters()
		var conns int
		_ = w.pool.QueryRow(context.Background(), "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND client_addr = $1::inet", dockerIP(t, boxName)).Scan(&conns)
		fmt.Printf("%-24s API %6.2f ms/s, Postgres %6.2f ms/s, %6.0f statements/min, %5.0f commits/min, WAL %5.1f kB/min, %d connections, API %.1f MB\n", what,
			(w.api.cpu()-api)/s*1000, (w.pg.cpu()-pg)/s*1000, float64(count()-queries)/s*60, (now.commits-was.commits)/s*60, (now.wal-was.wal)/s*60/1000, conns, w.api.memory())
		w.profile(strings.ReplaceAll(what, " ", "-"))
		return w.api.memory()
	}
	empty := watch("nobody")
	w.settle(streams)
	ctx, cancel := context.WithCancel(context.Background())
	var wg sync.WaitGroup
	for _, p := range w.people[:streams] {
		open := make(chan struct{})
		wg.Go(func() { w.live(ctx, p, open, nil) })
		<-open
	}
	require.EqualValues(t, streams, w.online.Load())
	held := watch(fmt.Sprintf("%d open apps", streams))
	fmt.Printf("%.1f kB each\n", (held-empty)*1024/float64(streams))
	cancel()
	wg.Wait()
}

// slowness is how much more of a core a fixed piece of work takes right now
// than on this laptop when it does nothing else.
func (w *town) slowness() float64 {
	const quiet = 0.100
	was := w.pg.cpu()
	for range 2 {
		var n int
		require.NoError(w.t, w.pool.QueryRow(context.Background(), "SELECT count(md5(i::text)) FROM generate_series(1, 40000) i").Scan(&n))
	}
	took := w.pg.cpu() - was
	w.spins = append(w.spins, took)
	return took / quiet
}
