package storm

import (
	"encoding/json"
	"fmt"
	"math"
	"math/rand"
	"net/http"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// TestPhonesOnOneList has several phones send a visit's changes to the same
// few lines at the same moment, over both servers: batches and single
// changes, cut off before their answer, sent twice, sent again. In some lives
// someone is removed, or a phone signed out, halfway. Nobody can tell the
// order, but whatever it was, what each phone was answered and what is on the
// list afterwards must fit one.
func TestPhonesOnOneList(t *testing.T) {
	first := newWorld(t)
	from, to := seeds(t, 15)
	jobs := make(chan int64)
	var wg sync.WaitGroup
	var bad atomic.Int64
	for i := range env("STORM_WORKERS", 2) {
		w := first
		if i > 0 {
			w = newWorld(t)
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			for seed := range jobs {
				for try := range env("STORM_AGAIN", 1) {
					if l := w.phones(seed); len(l.faults) > 0 {
						bad.Add(1)
						t.Errorf("seed %d (time %d):\n  %s\n%s", seed, try+1, strings.Join(l.faults[:min(len(l.faults), 6)], "\n  "), l.tell(env("STORM_TAIL", 60)))
					}
				}
			}
		}()
	}
	start := time.Now()
	for seed := from; seed <= to; seed++ {
		jobs <- seed
	}
	close(jobs)
	wg.Wait()
	t.Logf("%d lists, %d with a fault, %d requests, %s", to-from+1, bad.Load(), requests.Load(), time.Since(start).Round(time.Second))
}

// phone is one session of someone. A second phone of theirs has another.
type phone struct {
	person
	left atomic.Int64 // when they were surely out: removed, or signed out
}

// said is one change a phone asked for, and what came of it.
type said struct {
	by          *phone
	method      string
	path        string
	body        m
	key         string
	line        string // the line it is about; for an amount, the one it went to
	sent, heard int64  // when the first copy left, and when the answer came
	place       int    // its place among those sent together
	status      int
	raw         string
	unsure      bool // a copy of it was never answered
}

func (s *said) String() string {
	return fmt.Sprintf("%s %s %s %s -> %d", s.by.name, s.method, s.path, brief(s.body), s.status)
}

// before reports whether s was over when o began.
func (s *said) before(o *said) bool {
	return s.heard < o.sent || s.sent == o.sent && s.by == o.by && s.place < o.place
}

func (w *world) phones(seed int64) *life {
	r := rand.New(rand.NewSource(seed))
	l := &life{w: w, seed: seed}
	l.mu.Lock()
	defer l.mu.Unlock()
	w.reset(time.Date(2027, 6, 14, 10, 0, 0, 0, time.UTC))

	began := time.Now()
	clock := func() int64 { return int64(time.Since(began)) + 1 }
	var people []*phone
	for i, name := range []string{"anna", "ben", "cleo"} {
		p := &phone{person: person{name: name, node: i % 2, email: fmt.Sprintf("%s.%d.%d@example.com", name, seed, requests.Load())}}
		if !p.session(send(w.nodes[p.node], "", "POST", "/auth/register", nil, m{"email": p.email, "password": password, "first_name": name, "last_name": ""}, 0)) {
			w.t.Fatal("nobody can sign up")
		}
		people = append(people, p)
	}
	anna, cleo := people[0], people[2]
	second := &phone{person: person{name: "anna's tablet", node: 1, id: anna.id}}
	if !second.session(send(w.nodes[1], "", "POST", "/auth/login", nil, m{"email": anna.email, "password": password}, 0)) {
		w.t.Fatal("nobody can sign in")
	}
	must := func(p *phone, method, path string, body any) answer {
		a := l.call(p.node, &p.person, method, path, nil, body, 0)
		if !a.ok() {
			w.t.Fatalf("%s %s: %s", method, path, a.short())
		}
		return a
	}
	home := must(anna, "POST", "/groups", m{"name": "one list", "currency": "EUR", "time_zone": "UTC"}).field("id")
	for _, p := range people[1:] {
		must(p, "POST", "/groups/join", m{"code": must(anna, "POST", "/groups/"+home+"/members", m{"role": "member"}).field("code")})
	}
	list := must(anna, "POST", "/lists", m{"group_id": home, "name": "Groceries", "type": "shopping"}).field("id")
	base := "/lists/" + list + "/items"

	// What the lines were at first, as said by nobody in particular.
	names := []string{"milk", "eggs", "bread", "rice"}
	at := time.Now().Add(time.Duration(w.shift.Load())).UTC()
	var all []*said
	var lines []string
	for _, name := range names[:2+r.Intn(3)] {
		body := m{"name": name, "quantity": float64(1 + r.Intn(3))}
		a := must(anna, "POST", base, body)
		all = append(all, &said{by: anna, method: "POST", path: base, body: body, line: a.field("id"), status: a.status})
		lines = append(lines, a.field("id"))
	}

	exact := chance(r, 70) // no amounts typed over: what was added adds up
	script := func(p *phone, r *rand.Rand) (visits [][]*said) {
		for range 1 + r.Intn(3) {
			var visit []*said
			size := 1
			if chance(r, 80) {
				size += r.Intn(9)
			}
			for range size {
				s := &said{by: p, key: id(r), line: lines[r.Intn(len(lines))]}
				s.method, s.path = "PATCH", base+"/"+s.line
				switch k := r.Intn(100); {
				case k < 30:
					s.body = m{"checked": chance(r, 65)}
				case k < 55:
					s.method, s.path, s.line = "POST", base+"/add", ""
					s.body = m{"name": names[r.Intn(len(names))], "amount": float64(1 + r.Intn(3))}
				case k < 62:
					s.body = m{"note": l.name("lin")}
				case k < 69:
					s.body = m{"price_cents": float64(r.Intn(900))}
				case k < 73:
					s.body = m{"name": l.name("lin")}
				case k < 76 && !exact:
					s.body = m{"quantity": float64(1 + r.Intn(9))}
				case k < 79:
					s.body = m{"note": l.name("lin"), "expected_updated_at": at.Format(time.RFC3339Nano)}
				case k < 87:
					s.method, s.body = "DELETE", nil
				case k < 91 && size == 1:
					s.method, s.path, s.body = "POST", s.path+"/restore", nil
				case k < 93:
					s.method, s.path, s.line, s.body = "POST", base+"/clear", "", m{"only_checked": true}
				case k < 96:
					s.method, s.path, s.line = "POST", "/lists/"+list+"/reorder", ""
					order := slices.Clone(lines)
					r.Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
					s.body = m{"item_ids": order}
				default:
					s.method, s.path, s.line = "POST", base, ""
					s.body = m{"name": l.name("lin"), "quantity": float64(1 + r.Intn(3))}
				}
				visit = append(visit, s)
			}
			visits = append(visits, visit)
		}
		return visits
	}

	phones := []*phone{anna, people[1], cleo, second}
	screens := []*screen{l.open(people[1], 0, home, list), l.open(anna, 1, home, list), l.open(cleo, r.Intn(2), home, list)}
	trouble := r.Intn(3)
	var going sync.WaitGroup
	for _, p := range phones {
		visits, mine := script(p, r), rand.New(rand.NewSource(r.Int63()))
		for _, visit := range visits {
			all = append(all, visit...)
		}
		going.Add(1)
		go func() {
			defer going.Done()
			for _, visit := range visits {
				w.visit(p, visit, mine, clock)
			}
		}()
	}
	if trouble > 0 {
		wait := time.Duration(r.Intn(25)) * time.Millisecond
		going.Add(1)
		go func() {
			defer going.Done()
			time.Sleep(wait)
			token, refresh := anna.tokens()
			if trouble == 1 {
				if a := send(w.nodes[0], token, "DELETE", "/groups/"+home+"/members/"+cleo.id, nil, nil, 0); a.ok() {
					cleo.left.Store(clock())
				} else {
					w.t.Errorf("seed %d: cleo is not removed: %s", seed, a.short())
				}
				return
			}
			token, refresh = second.tokens()
			if a := send(w.nodes[0], token, "POST", "/auth/logout", nil, m{"refresh_token": refresh}, 0); a.ok() {
				second.left.Store(clock())
			}
		}()
	}
	going.Wait()
	slices.SortStableFunc(all, func(a, b *said) int { return int(a.sent - b.sent) })
	for _, s := range all {
		l.say("%5.1f-%5.1f ms  %s", float64(s.sent)/1e6, float64(s.heard)/1e6, s)
	}
	before := w.still()
	l.fits(home, list, all, lines, exact)
	for _, s := range screens {
		s.check()
	}
	l.sentOnceMore(all, before)
	for n, node := range w.nodes {
		for _, line := range strings.Split(node.log.take(), "\n") {
			if strings.Contains(line, "deadlock detected") {
				w.deadlocks = append(w.deadlocks, line)
			} else if !strings.Contains(line, "context canceled") && (strings.Contains(line, `"level":"error"`) || strings.Contains(line, "panic")) {
				l.wrong("server %d logs: %s", n, line[:min(len(line), 700)])
			}
		}
	}
	return l
}

// visit sends changes as the app does: together, and again with their keys
// until each is answered. One by itself may go out on its own route.
func (w *world) visit(p *phone, visit []*said, r *rand.Rand, clock func() int64) {
	// The app sends a restore by itself: the batch does not take it.
	alone := len(visit) == 1 && (strings.HasSuffix(visit[0].path, "/restore") || chance(r, 50))
	cut := time.Duration(0)
	if chance(r, 30) {
		cut = time.Duration(1+r.Intn(15000)) * time.Microsecond
	}
	twice := chance(r, 20)
	token, _ := p.tokens()
	for i, s := range visit {
		s.sent, s.place = clock(), i
		s.sent = visit[0].sent
	}
	for try := 0; len(visit) > 0 && try < 300; try++ {
		n := w.nodes[(p.node+try)%2]
		ask := func(n *node, cut time.Duration) answer {
			if s := visit[0]; alone {
				var body any
				if s.body != nil {
					body = s.body
				}
				return send(n, token, s.method, s.path, map[string]string{"Idempotency-Key": s.key}, body, cut)
			}
			ops := make([]m, len(visit))
			for i, s := range visit {
				ops[i] = m{"method": s.method, "path": s.path, "idempotency_key": s.key}
				if s.body != nil {
					ops[i]["body"] = s.body
				}
			}
			return send(n, token, "POST", "/lists/ops", nil, m{"ops": ops}, cut)
		}
		var other chan struct{}
		if twice && try == 0 {
			other = make(chan struct{})
			go func() { defer close(other); ask(w.nodes[(p.node+1)%2], 0) }()
		}
		a := ask(n, cut)
		if other != nil {
			<-other
		}
		cut = 0
		heard := clock()
		if a.status == 0 || other != nil {
			for _, s := range visit {
				s.unsure = true
			}
		}
		switch {
		case a.verdict() == "later" && a.status != 401:
		case alone || !a.ok():
			for _, s := range visit {
				s.status, s.heard, s.raw = a.status, heard, string(a.body)
			}
			return
		default:
			var res struct {
				Results []struct {
					Status int             `json:"status"`
					Body   json.RawMessage `json:"body"`
					Retry  string          `json:"retry_after"`
				} `json:"results"`
			}
			_ = json.Unmarshal(a.body, &res)
			for _, one := range res.Results {
				got := answer{status: one.Status, header: http.Header{}}
				if one.Retry != "" {
					got.header.Set("Retry-After", one.Retry)
				}
				if got.verdict() == "later" {
					break
				}
				s := visit[0]
				s.status, s.heard, s.raw = one.Status, heard, string(one.Body)
				visit = visit[1:]
			}
		}
		time.Sleep(time.Duration(2+r.Intn(8)) * time.Millisecond)
	}
}

func (s *said) ok() bool { return s.status >= 200 && s.status < 300 }

// fits holds the list, and what everyone was answered, against each other.
func (l *life) fits(home, list string, all []*said, first []string, exact bool) {
	type row struct {
		ID, Name, Note, Unit string
		Quantity             float64
		Checked, Gone        bool
		Price                *float64
		Event                bool
	}
	rows, base := map[string]*row{}, "/lists/"+list+"/items"
	var added float64
	for _, raw := range l.w.strings(`
		SELECT jsonb_build_object('ID', i.id, 'Name', i.name, 'Note', i.note, 'Unit', i.unit, 'Quantity', i.quantity,
			'Checked', i.checked, 'Gone', i.deleted_at IS NOT NULL, 'Price', i.price_cents,
			'Event', EXISTS (SELECT 1 FROM sse_events e WHERE e.group_id = $1 AND (e.payload->>'item_id' = i.id::text OR e.event_type IN ('list:items_cleared', 'list:items_reordered')) AND e.created_at >= i.updated_at))::text
		FROM list_items i WHERE i.list_id = $2`, home, list) {
		var got row
		if err := json.Unmarshal([]byte(raw), &got); err != nil {
			l.w.t.Fatal(err)
		}
		rows[got.ID] = &got
		added -= got.Quantity
	}

	of := map[string][]*said{}
	maybe := false
	hand := map[string]bool{} // opened, named or made by hand: may stand beside its like
	for _, s := range all {
		if s.status == 0 || s.status >= 500 {
			l.wrong("%s: never judged", s)
			continue
		}
		out := s.by.left.Load()
		switch {
		case out > 0 && s.sent > out && s.ok():
			l.wrong("%s, after they were out", s)
		case out > 0 && !s.ok() && (s.status == 401 || s.status == 403 || s.status == 404):
			// They were on their way out. A copy that nobody answered may
			// have come through before.
			maybe = maybe || s.unsure
			continue
		case s.status == 401 || s.status == 403 || s.status == 400 || s.status == 422:
			if s.by.left.Load() == 0 {
				l.wrong("%s: refused though nothing stands against it: %s", s, s.raw)
			}
			continue
		}
		if strings.HasSuffix(s.path, "/reorder") {
			// Lines that are gone by now are no reason to refuse it.
			if !s.ok() {
				l.wrong("%s: refused for nothing: %s", s, s.raw)
			}
			continue
		}
		if strings.HasSuffix(s.path, "/clear") {
			var got struct {
				Cleared []string `json:"deleted_ids"`
			}
			if json.Unmarshal([]byte(s.raw), &got) != nil || !s.ok() {
				l.wrong("%s: answers %s", s, s.raw)
			}
			for _, line := range got.Cleared {
				one := *s
				one.method, one.path, one.body, one.line = "DELETE", base+"/"+line+" (cleared)", nil, line
				of[line] = append(of[line], &one)
			}
			continue
		}
		if s.ok() {
			var got struct {
				ID       string  `json:"id"`
				Quantity float64 `json:"quantity"`
				Checked  bool    `json:"checked"`
			}
			_ = json.Unmarshal([]byte(s.raw), &got)
			if s.line == "" {
				if s.line = got.ID; rows[s.line] == nil {
					l.wrong("%s: answered with a line that is not there: %s", s, s.raw)
					continue
				}
			}
			if strings.HasSuffix(s.path, "/add") && (got.Checked || got.Quantity < s.body["amount"].(float64)) {
				l.wrong("%s: the amount went on %s", s, s.raw)
			}
			if q, ok := s.body["quantity"].(float64); ok && s.method == "POST" {
				added += q
			}
			if q, ok := s.body["amount"].(float64); ok {
				added += q
			}
			if s.body["checked"] == false || s.body["name"] != nil && s.body["amount"] == nil || strings.HasSuffix(s.path, "/restore") {
				hand[s.line] = true
			}
		}
		of[s.line] = append(of[s.line], s)
	}
	if maybe {
		return
	}
	if exact && math.Abs(added) > 0.001 {
		l.wrong("what was put on the list and what is on it differ by %v", added)
	}

	// An answer is the line as it then is: with this change, or with one that
	// came right after.
	for _, s := range all {
		var got map[string]any
		if !s.ok() || s.method != "PATCH" || json.Unmarshal([]byte(s.raw), &got) != nil {
			continue
		}
		for field, want := range s.body {
			is, set := got[field]
			if !set && field == "note" {
				is = ""
			}
			if field != "expected_updated_at" && is != want && !slices.ContainsFunc(of[s.line], func(o *said) bool {
				v, sets := o.sets(field)
				return o != s && sets && v == is && !o.before(s)
			}) {
				l.wrong("%s: answers %s", s, s.raw)
			}
		}
	}

	open := map[string]string{}
	for lineID, line := range rows {
		if !line.Gone && !line.Checked && !hand[lineID] {
			if beside := open[line.Name]; beside != "" {
				l.wrong("two open lines of %s, made by amounts alone: %s and %s", line.Name, beside, lineID)
			}
			open[line.Name] = lineID
		}
		if !line.Event {
			l.wrong("nobody was told of the last change of line %s (%s)", lineID, line.Name)
		}
		if of[lineID] == nil {
			l.wrong("line %s (%s) was made by nobody", lineID, line.Name)
		}
		now := map[string]any{"checked": line.Checked, "name": line.Name, "note": line.Note, "gone": line.Gone}
		if line.Price != nil {
			now["price_cents"] = *line.Price
		}
		if !exact {
			now["quantity"] = line.Quantity
		}
		// A change that went through, and that nothing later undid, stands.
		for field, is := range now {
			var last []*said
			var could []any
			for _, s := range of[lineID] {
				if v, ok := s.sets(field); ok && s.ok() {
					last = append(last, s)
					could = append(could, v)
				}
			}
			fits, moved := len(last) == 0, false
			for i, s := range last {
				over := slices.ContainsFunc(last, func(o *said) bool { return o != s && s.before(o) })
				fits = fits || !over && could[i] == is
			}
			if field == "quantity" {
				moved = slices.ContainsFunc(of[lineID], func(s *said) bool { return s.body["amount"] != nil })
			}
			if !fits && !moved {
				l.wrong("line %s has %s %v; nobody's last word on it was that: %v", lineID, field, is, last)
			}
		}
		// Whatever was refused, was refused for something.
		for _, s := range of[lineID] {
			if s.ok() {
				for _, o := range of[lineID] {
					if o.method == "DELETE" && o.ok() && o.before(s) && s.method == "PATCH" &&
						!slices.ContainsFunc(of[lineID], func(b *said) bool {
							return strings.HasSuffix(b.path, "/restore") && b.ok() && !b.before(o) && !s.before(b)
						}) {
						l.wrong("%s: it was deleted by then", s)
					}
				}
				continue
			}
			why := false
			for _, o := range of[lineID] {
				// A visit sent twice may have met what it did itself further on:
				// a refusal is not kept for the second time.
				if o == s || !o.ok() || s.before(o) && (s.by != o.by || s.sent != o.sent) {
					continue
				}
				why = why || s.status == 404 && o.method == "DELETE" || s.status == 409 && s.body["expected_updated_at"] != nil
			}
			if s.status == 409 && s.body["expected_updated_at"] != nil {
				why = true // the line was new when the edit began
			}
			if !why {
				l.wrong("%s: refused for nothing: %s", s, s.raw)
			}
		}
	}
	_ = first
}

// sets is what s makes of a field of its line.
func (s *said) sets(field string) (any, bool) {
	if field == "gone" {
		return s.method == "DELETE", s.method == "DELETE" || s.method == "POST" && !strings.HasSuffix(s.path, "/add")
	}
	v, ok := s.body[field]
	if field == "checked" && !ok && s.method == "POST" && !strings.HasSuffix(s.path, "/restore") {
		return false, true
	}
	return v, ok
}

// sentOnceMore sends every change again, as an app does that was killed
// before it noted the answers.
func (l *life) sentOnceMore(all []*said, before string) {
	for _, s := range all {
		if s.key == "" || s.by.left.Load() != 0 || !s.ok() || strings.HasSuffix(s.path, "/restore") {
			continue
		}
		told := l.w.count("SELECT count(*) FROM sse_events")
		a := l.call(int(s.sent%2), &s.by.person, "POST", "/lists/ops", nil, m{"ops": []m{{"method": s.method, "path": s.path, "idempotency_key": s.key, "body": s.body}}}, 0)
		if now := l.w.count("SELECT count(*) FROM sse_events"); now != told {
			l.wrong("%s, sent again, is told to the household again: %v", s,
				l.w.strings(fmt.Sprintf("SELECT id || ' ' || event_type || ' ' || payload::text || ' ' || created_at::text || ' now ' || clock_timestamp()::text FROM (SELECT * FROM sse_events ORDER BY id DESC LIMIT %d) e", now-told)))
		}
		var res struct {
			Results []struct {
				Status int             `json:"status"`
				Body   json.RawMessage `json:"body"`
			} `json:"results"`
		}
		_ = json.Unmarshal(a.body, &res)
		if len(res.Results) != 1 || (res.Results[0].Status < 300) != s.ok() || s.ok() && strings.TrimSpace(string(res.Results[0].Body)) != strings.TrimSpace(s.raw) && s.raw != "" && s.raw != "null" {
			l.wrong("%s, sent again, answers %s; the first time %s", s, a.short(), s.raw)
		}
	}
	if after := l.w.still(); after != before {
		l.wrong("everything sent once more changed %s", differ(before, after))
	}
}
