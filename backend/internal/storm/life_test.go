package storm

import (
	"fmt"
	"math/rand"
	"net/http"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
)

// A life is one or two households drawn from a seed, step by step. Each step
// has a random source of its own, so that leaving steps out (shrink) does not
// change what the others draw.
type life struct {
	w     *world
	seed  int64
	mix   mix
	mu    sync.Mutex // held by whoever is thinking; let go of while a request is under way
	loose bool       // several people at once: no answer can be foretold
	step  int

	people []*person
	homes  []*home
	late   []lateOp
	named  int

	calls   []call // changes that went through, for others to try
	follow  []*follower
	money   map[string]string // household to its balances after the last step
	did     string            // the area of what just happened
	often   map[string]bool   // lines put on a list more than once on purpose
	cleared map[string]bool   // lines a clear took away
	moved   bool              // this step may have moved money: a merge, a job
	story   []string
	faults  []string
}

// lateOp is a change a phone could not send at the time.
type lateOp struct {
	due int
	run func(r *rand.Rand)
}

// mix is a kind of life: which things happen how often, and how bad the
// network is.
type mix struct {
	name   string
	weight map[string]int // op area to weight
	crowd  bool           // several people at the same moment
	bad    bool           // answers lost, requests twice, sent late
	live   bool           // someone follows only the live events
	people int
}

// home is a household as the model knows it.
type home struct {
	l        *life
	id       string
	name     string
	currency string
	zone     *time.Location
	members  []*person // living there, in move-in order
	past     []*person // lived there and may read their own money
	movedIn  []*person // everyone who ever moved in, in the order they first did
	invites  []string
	dead     bool

	things []*thing
}

func (l *life) say(format string, args ...any) {
	l.story = append(l.story, fmt.Sprintf("%3d %s  ", l.step, l.w.now().UTC().Format("Mon 01-02 15:04"))+fmt.Sprintf(format, args...))
}

// tell is the end of the story, its ids cut short.
func (l *life) tell(lines int) string {
	return longID.ReplaceAllString(strings.Join(l.story[max(0, len(l.story)-lines):], "\n"), "$1")
}

var longID = regexp.MustCompile(`([0-9a-f]{8})-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`)

// wrong writes down something that must not be.
func (l *life) wrong(format string, args ...any) {
	msg := fmt.Sprintf(format, args...)
	if known := os.Getenv("STORM_KNOWN"); known != "" && regexp.MustCompile(known).MatchString(msg) {
		l.say("known: %s", msg)
		return
	}
	l.faults = append(l.faults, msg)
	l.say("WRONG: %s", msg)
}

func pick[T any](r *rand.Rand, all []T) (v T, ok bool) {
	if len(all) == 0 {
		return v, false
	}
	return all[r.Intn(len(all))], true
}

func chance(r *rand.Rand, percent int) bool { return r.Intn(100) < percent }

func id(r *rand.Rand) string {
	var b [16]byte
	_, _ = r.Read(b[:])
	u, _ := uuid.FromBytes(b[:])
	u[6], u[8] = u[6]&0x0f|0x40, u[8]&0x3f|0x80
	return u.String()
}

// name is a name nothing else has, whose first letters say what it names:
// zexp7 in an answer to someone who may not read expenses is a leak.
func (l *life) name(kind string) string {
	l.named++
	return fmt.Sprintf("z%s%d", kind, l.named)
}

// ---------------------------------------------------------------------------
// Sending
// ---------------------------------------------------------------------------

// want is what must come of a request.
type want int

const (
	either  want = iota // cannot be told: someone else may have been first
	works               // nothing stands against it
	refused             // they may not, or it is not there
)

// get reads as p, renewing the session as the app does.
func (l *life) get(n int, p *person, path string, header map[string]string) answer {
	return l.call(n, p, "GET", path, header, nil, 0)
}

// call sends one request, letting others think meanwhile.
func (l *life) call(n int, p *person, method, path string, header map[string]string, body any, cut time.Duration) answer {
	l.mu.Unlock()
	defer l.mu.Lock()
	token := ""
	if p != nil {
		token, _ = p.tokens()
	}
	a := send(l.w.nodes[n], token, method, path, header, body, cut)
	if a.status == http.StatusUnauthorized && p != nil && !p.gone && p.refreshed(l.w.nodes[n], token) {
		token, _ = p.tokens()
		a = send(l.w.nodes[n], token, method, path, header, body, cut)
	}
	return a
}

// refreshed renews the session unless someone else just did.
func (p *person) refreshed(n *node, old string) bool {
	p.renew.Lock()
	defer p.renew.Unlock()
	token, refresh := p.tokens()
	if token != old {
		return true
	}
	if p.session(send(n, "", "POST", "/auth/token/refresh", nil, map[string]any{"refresh_token": refresh}, 0)) {
		return true
	}
	// An account that was not used for a week signs in again.
	return p.email != "" && p.session(send(n, "", "POST", "/auth/login", nil, map[string]any{"email": p.email, "password": password}, 0))
}

// verdict is what the app's outbox makes of an answer
// (frontend/lib/repositories/outbox_error_classifier.dart).
func (a answer) verdict() string {
	switch {
	case a.status == 0, a.status == 401, a.status == 408, a.status == 429,
		a.status == 502, a.status == 503, a.status == 504,
		a.status == 409 && a.header.Get("Retry-After") != "":
		return "later"
	case a.status < 400:
		return "done"
	case a.status >= 500:
		return "strike"
	}
	return "refused"
}

// do makes one change as p's app would: through the outbox, with one
// idempotency key until a server has judged it. The network of a bad life
// loses answers and sends things twice.
func (l *life) do(r *rand.Rand, p *person, method, path string, body any, w want) answer {
	n := p.node
	if chance(r, 20) {
		n = 1 - n
	}
	if l.loose {
		w = either
	}
	head := map[string]string{"Idempotency-Key": id(r)}
	if path == "/lists/ops" {
		head = nil // each op carries its own (frontend/lib/services/list_service.dart)
	}
	trouble := 100
	if l.mix.bad {
		trouble = r.Intn(100)
	}
	var a answer
	if trouble >= 50 && trouble < 56 && l.step > 0 && queued.MatchString(path) {
		// The phone is offline: the change goes out when it is back, among
		// what housemates did meanwhile.
		l.say("%s %s %s %s waits for a connection", p.name, method, path, brief(body))
		l.late = append(l.late, lateOp{l.step + 1 + r.Intn(12), func(r *rand.Rand) {
			if p.gone {
				return
			}
			a := l.call(n, p, method, path, head, body, 0)
			for try := 0; try < 100 && a.verdict() == "later"; try++ {
				l.nap(time.Duration(5+try) * time.Millisecond)
				a = l.call(n, p, method, path, head, body, 0)
			}
			l.judge(p, method, path, body, a, either)
			l.moved = true
			l.adoptQuietly()
		}})
		return answer{}
	}
	switch {
	case trouble < 12:
		// The answer is lost, or the request never got through; the app
		// tries again until it hears one.
		cut := time.Duration(r.Intn(12000)) * time.Microsecond
		a = l.call(n, p, method, path, head, body, cut)
		if a.status != 0 {
			break
		}
		l.say("%s %s %s: hung up after %s", p.name, method, path, cut)
		for try := 0; try < 200 && a.verdict() == "later"; try++ {
			l.nap(time.Duration(5+try) * time.Millisecond)
			a = l.call((n+try)%2, p, method, path, head, body, 0)
		}
	case trouble < 20:
		// Two copies on their way at the same moment, to either server.
		first := make(chan answer, 1)
		l.mu.Unlock()
		go func() {
			token, _ := p.tokens()
			first <- send(l.w.nodes[1-n], token, method, path, head, body, 0)
		}()
		l.mu.Lock()
		a = l.call(n, p, method, path, head, body, 0)
		l.mu.Unlock()
		other := <-first
		l.mu.Lock()
		if other.verdict() != "later" {
			l.judge(p, method, path, body, other, either)
		}
		for try := 0; try < 200 && a.verdict() == "later"; try++ {
			l.nap(time.Duration(5+try) * time.Millisecond)
			a = l.call(n, p, method, path, head, body, 0)
		}
	default:
		a = l.call(n, p, method, path, head, body, 0)
		for try := 0; try < 50 && l.loose && a.verdict() == "later"; try++ {
			l.nap(time.Duration(5+try) * time.Millisecond)
			a = l.call(n, p, method, path, head, body, 0)
		}
	}
	l.judge(p, method, path, body, a, w)
	if trouble >= 20 && trouble < 40 && a.ok() && !l.loose && !strings.HasPrefix(path, "/auth/") {
		// The answer came, the app was killed before it wrote that down.
		l.again(r, p, method, path, head, body, a)
	}
	if at := l.w.now(); trouble >= 40 && trouble < 50 && a.ok() && !l.loose && queued.MatchString(path) {
		// A copy that was held up somewhere on the way arrives much later.
		l.late = append(l.late, lateOp{l.step + 1 + r.Intn(12), func(r *rand.Rand) {
			if !p.gone && l.w.now().Sub(at) < 6*24*time.Hour {
				l.again(r, p, method, path, head, body, a)
			}
		}})
	}
	return a
}

// queued are the changes the app keeps until a server has judged them.
var queued = regexp.MustCompile("^/(lists|expenses|chores|meal-plans|recipes|pinwall|settlements|recurring-expenses)(/|$)")

func (l *life) nap(d time.Duration) {
	l.mu.Unlock()
	time.Sleep(d)
	l.mu.Lock()
}

// again sends a change that was answered once more: the same answer, and not
// a row in the database different.
func (l *life) again(r *rand.Rand, p *person, method, path string, head map[string]string, body any, first answer) {
	before := l.w.still()
	second := l.call(r.Intn(2), p, method, path, head, body, 0)
	if path == "/lists/ops" && strings.Contains(string(first.body), "retry_after") {
		return // the first time stopped halfway: this one goes on from there
	}
	if second.status != first.status || string(second.body) != string(first.body) {
		if p.gone || second.status == 401 {
			return
		}
		l.wrong("%s %s by %s, sent again with its key, answers %s; the first time %s", method, path, p.name, second.short(), first.short())
	}
	if after := l.w.still(); after != before {
		l.wrong("%s %s by %s, sent again with its key, changed %s; the last news: %s", method, path, p.name, differ(before, after),
			strings.Join(l.w.strings("SELECT e.id || ' ' || e.event_type || ' ' || e.payload::text || ' ' || e.created_at FROM sse_events e ORDER BY e.id DESC LIMIT 4"), "; "))
	}
}

// judge writes the request down and holds its answer against what must come
// of it.
func (l *life) judge(p *person, method, path string, body any, a answer, w want) {
	name := "nobody"
	if p != nil {
		name = p.name
	}
	l.say("%s %s %s %s -> %s", name, method, path, brief(body), a.short())
	l.w.tallied(method, path, a)
	switch {
	case p != nil && p.gone && a.status == 401:
		// They deleted their account while this was on its way.
	case a.status >= 500 && !(a.status == 503 && strings.Contains(path, "/billing/")):
		l.wrong("%s %s by %s answers %s", method, path, name, a.short())
	case a.status == 0:
		l.wrong("%s %s by %s is never answered: %v", method, path, name, a.err)
	case a.verdict() == "later":
		l.wrong("%s %s by %s is put off for good: %s", method, path, name, a.short())
	case w == works && !a.ok():
		l.wrong("%s %s %s by %s is refused though nothing stands against it: %s", method, path, brief(body), name, a.short())
	case w == refused && a.ok():
		l.wrong("%s %s %s by %s goes through though it must not: %s", method, path, brief(body), name, a.short())
	}
}

func brief(body any) string {
	if body == nil {
		return ""
	}
	s := fmt.Sprintf("%v", body)
	s = strings.TrimPrefix(s, "map")
	if len(s) > 300 {
		s = s[:300] + "…"
	}
	return s
}

// ---------------------------------------------------------------------------
// Living
// ---------------------------------------------------------------------------

// op is one thing that happens in a household.
type op struct {
	area   string
	weight int
	name   string
	run    func(h *home, r *rand.Rand)
}

var ops []op

func register(area string, weight int, name string, run func(h *home, r *rand.Rand)) bool {
	ops = append(ops, op{area, weight, name, run})
	return true
}

func (m mix) ops() (out []op, total int) {
	for _, o := range ops {
		if w := m.weight[o.area]; w > 0 {
			o.weight *= w
			out = append(out, o)
			total += o.weight
		}
	}
	slices.SortStableFunc(out, func(a, b op) int { return strings.Compare(a.name, b.name) })
	return out, total
}

// oneStep lets one thing happen in one household.
func (l *life) oneStep(r *rand.Rand) {
	all, total := l.mix.ops()
	h := l.homes[0]
	if len(l.homes) > 1 && chance(r, 25) {
		h = l.homes[1+r.Intn(len(l.homes)-1)]
	}
	if h.dead {
		return
	}
	at := r.Intn(total)
	for _, o := range all {
		if at -= o.weight; at < 0 {
			l.did = o.area
			l.say("* %s", o.name)
			defer func() {
				// In a crowd the last one may leave halfway through.
				if what := recover(); what != nil && len(h.members) > 0 {
					panic(what)
				}
			}()
			o.run(h, r)
			return
		}
	}
}

// live runs the given steps of the life of seed and returns what went wrong.
func (w *world) live(seed int64, m mix, steps []int, stopAtFirst bool) *life {
	l := &life{w: w, seed: seed, mix: m, often: map[string]bool{}, cleared: map[string]bool{}}
	l.mu.Lock()
	defer l.mu.Unlock()
	start := rand.New(rand.NewSource(seed))
	w.reset(someMoment(start))
	l.moveIn(start)
	for _, i := range steps {
		if len(l.faults) > 0 && stopAtFirst {
			break
		}
		l.step = i
		r := rand.New(rand.NewSource(seed*1_000_003 + int64(i)))
		l.sendLate(r)
		if m.crowd {
			l.together(r)
		} else {
			l.oneStep(r)
			l.checkOften()
		}
		if i%8 == 7 {
			l.check()
		}
	}
	for _, f := range l.follow {
		defer func() {
			if f.stop != nil {
				f.stop()
			}
		}()
	}
	l.step++
	for _, op := range l.late {
		op.run(start)
	}
	l.late = nil
	l.check()
	for n, node := range w.nodes {
		for _, line := range strings.Split(node.log.take(), "\n") {
			if strings.Contains(line, "context canceled") {
				if os.Getenv("STORM_LOG") != "" {
					fmt.Println("server:", line)
				}
				continue // someone hung up
			}
			if strings.Contains(line, "deadlock detected") {
				// Postgres stops one of two and the phone sends it again.
				w.deadlocks = append(w.deadlocks, line)
				continue
			}
			if strings.Contains(line, `"level":"error"`) || strings.Contains(line, "ERR ") || strings.Contains(line, "panic") {
				l.wrong("server %d logs: %s", n, line[:min(len(line), 700)])
			}
		}
	}
	return l
}

// together is several people doing things at the same moment.
func (l *life) together(r *rand.Rand) {
	l.loose = true
	var wg sync.WaitGroup
	for range 3 + r.Intn(4) {
		mine := rand.New(rand.NewSource(r.Int63()))
		wg.Add(1)
		go func() {
			defer wg.Done()
			l.mu.Lock()
			defer l.mu.Unlock()
			for range 1 + mine.Intn(2) {
				l.oneStep(mine)
			}
		}()
	}
	l.mu.Unlock()
	wg.Wait()
	l.mu.Lock()
	l.loose = false
	l.w.still()
	l.adopt()
}

func (l *life) sendLate(r *rand.Rand) {
	var wait, due []lateOp
	for _, op := range l.late {
		if op.due <= l.step {
			due = append(due, op)
		} else {
			wait = append(wait, op)
		}
	}
	l.late = wait
	for _, op := range due {
		op.run(r)
	}
}

// someMoment is when a life begins: often shortly before something the
// clock or the calendar does.
func someMoment(r *rand.Rand) time.Time {
	moments := []time.Time{
		time.Date(2027, 3, 26, 0, 0, 0, 0, time.UTC),  // Europe's clocks go forward on the 28th
		time.Date(2027, 10, 29, 0, 0, 0, 0, time.UTC), // and back on the 31st
		time.Date(2027, 3, 12, 0, 0, 0, 0, time.UTC),  // New York forward on the 14th
		time.Date(2027, 11, 5, 0, 0, 0, 0, time.UTC),  // and back on the 7th
		time.Date(2027, 4, 1, 0, 0, 0, 0, time.UTC),   // Santiago and Auckland back
		time.Date(2027, 1, 29, 0, 0, 0, 0, time.UTC),  // months of 31, 28 and 31 days
		time.Date(2028, 2, 27, 0, 0, 0, 0, time.UTC),  // a 29th of February
		time.Date(2027, 12, 29, 0, 0, 0, 0, time.UTC), // New Year
		time.Date(2027, 6, 14, 0, 0, 0, 0, time.UTC),  // nothing at all
	}
	at, _ := pick(r, moments)
	return at.Add(time.Duration(r.Intn(48*60)) * time.Minute)
}

func steps(n int) []int {
	out := make([]int, n)
	for i := range out {
		out[i] = i
	}
	return out
}

// shrink leaves out steps as long as the life still goes wrong the same way.
func (w *world) shrink(seed int64, m mix, all []int, l *life, until time.Time) ([]int, *life) {
	kind := func(l *life) string {
		if len(l.faults) == 0 {
			return ""
		}
		return kindOf(l.faults[0])
	}
	want, best := kind(l), l
	for i, s := range all {
		if s > l.step {
			all = all[:i]
			break
		}
	}
	for size := (len(all) + 1) / 2; size > 0 && time.Now().Before(until); size /= 2 {
		for at := 0; at < len(all) && time.Now().Before(until); {
			fewer := append(slices.Clone(all[:at]), all[min(at+size, len(all)):]...)
			if try := w.live(seed, m, fewer, true); kind(try) == want {
				all, best = fewer, try
			} else {
				at += size
			}
		}
	}
	return all, best
}

// kindOf is a fault without its ids and numbers.
func kindOf(fault string) string {
	var b strings.Builder
	for _, word := range strings.Fields(fault) {
		if strings.ContainsAny(word, "0123456789") {
			word = "#"
		}
		b.WriteString(word + " ")
		if b.Len() > 90 {
			break
		}
	}
	return b.String()
}

func env(name string, def int) int {
	if n, err := strconv.Atoi(os.Getenv(name)); err == nil {
		return n
	}
	return def
}

// seeds reads STORM_SEEDS: "7", "1-200", or def lives from 1.
func seeds(t testing.TB, def int) (from, to int64) {
	raw := os.Getenv("STORM_SEEDS")
	if raw == "" {
		return 1, int64(def)
	}
	a, b, ranged := strings.Cut(raw, "-")
	from, err := strconv.ParseInt(a, 10, 64)
	if err == nil && ranged {
		to, err = strconv.ParseInt(b, 10, 64)
	} else {
		to = from
	}
	if err != nil {
		t.Fatalf("STORM_SEEDS=%q: want 7 or 1-200", raw)
	}
	return from, to
}
