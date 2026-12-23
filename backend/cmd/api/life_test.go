package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"net/http/httptest"
	"os"
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The life of a household: people move in, spend, edit, settle, leave, are
// removed and restored, lose their phone and say "That was me", one request
// after another and all at once, in random orders. Whatever the order, the
// money adds up: every expense's splits are its amount, every balance is what
// the rows say, all balances together are zero, and nobody's coming or going
// moves a cent.

type person struct {
	id  uuid.UUID
	tok string
}

type life struct {
	s      *apiServer
	t      *testing.T
	g      string
	people []person
	addr   atomic.Int64
	mu     sync.Mutex
	log    []string
	bad    []string
	hangUp int // one write in this many loses its connection (0: none)
}

var foreign = []string{"EUR", "USD", "JPY", "KWD", "HUF"}

func (l *life) send(who person, method, path, key string, body any) reply {
	var raw []byte
	if body != nil {
		raw, _ = json.Marshal(body)
	}
	middleware.ResetLimit("ratelimit:user:" + who.id.String())
	req := httptest.NewRequest(method, "/api/v1"+path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+who.tok)
	if key != "" {
		req.Header.Set("Idempotency-Key", key)
	}
	n := l.addr.Add(1)
	// LIFE_HANGUPS=5: one write in five loses its connection somewhere on the
	// way, as a phone in a lift does.
	if l.hangUp > 0 && method != "GET" && int(n)%l.hangUp == 0 {
		ctx, cancel := context.WithTimeout(req.Context(), time.Duration(n%23)*400*time.Microsecond)
		defer cancel()
		req = req.WithContext(ctx)
	}
	req.RemoteAddr = fmt.Sprintf("11.%d.%d.%d:4000", (n>>16)&255, (n>>8)&255, n&255)
	rec := httptest.NewRecorder()
	l.s.handler.ServeHTTP(rec, req)
	r := reply{rec.Code, rec.Body.Bytes()}
	line := fmt.Sprintf("%s %s %s %s -> %d %s", who.id.String()[:4], method, path, trunc(raw), r.status, trunc(r.body))
	l.mu.Lock()
	if path[:min(len(path), 9)] != "/finance/" || method != "GET" {
		l.log = append(l.log, line)
	}
	if r.status >= 500 && req.Context().Err() == nil {
		l.bad = append(l.bad, "5XX "+line)
	}
	l.mu.Unlock()
	return r
}

// one reads a random value of the first column of a query, "" for none.
func (l *life) one(rng *rand.Rand, sql string, args ...any) string {
	rows, err := l.s.pool.Query(context.Background(), sql, args...)
	require.NoError(l.t, err)
	defer rows.Close()
	var all []string
	for rows.Next() {
		var v string
		require.NoError(l.t, rows.Scan(&v))
		all = append(all, v)
	}
	if len(all) == 0 {
		return uuid.NewString()
	}
	return all[rng.Intn(len(all))]
}

func (l *life) exec(sql string, args ...any) {
	_, err := l.s.pool.Exec(context.Background(), sql, args...)
	require.NoError(l.t, err)
}

func (l *life) living() []person {
	rows, err := l.s.pool.Query(context.Background(), "SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL", l.g)
	require.NoError(l.t, err)
	defer rows.Close()
	in := map[uuid.UUID]bool{}
	for rows.Next() {
		var id uuid.UUID
		require.NoError(l.t, rows.Scan(&id))
		in[id] = true
	}
	var out []person
	for _, p := range l.people {
		if in[p.id] {
			out = append(out, p)
		}
	}
	return out
}

// amount is a price in cents: mostly everyday, sometimes the edges.
func amount(rng *rand.Rand) int64 {
	switch rng.Intn(8) {
	case 0:
		return int64(rng.Intn(4))
	case 1:
		return int64(rng.Intn(20)) + 1
	case 2:
		return rng.Int63n(5_000_000_000)
	default:
		return int64(rng.Intn(30000)) + 1
	}
}

// split is a random way to share total between some of who.
func split(rng *rand.Rand, who []person, total int64) (string, []map[string]any) {
	rng.Shuffle(len(who), func(i, j int) { who[i], who[j] = who[j], who[i] })
	n := rng.Intn(len(who)) + 1
	mode := []string{"equal", "shares", "percentage", "exact", "amount"}[rng.Intn(5)]
	var out []map[string]any
	left, pct := total, int64(10000)
	for i, p := range who[:n] {
		row := map[string]any{"user_id": p.id}
		last := i == n-1
		switch mode {
		case "shares":
			row["shares"] = rng.Intn(5) + 1
		case "percentage":
			v := pct
			if !last {
				v = rng.Int63n(pct/int64(n-i)) + 1
			}
			row["percentage"], pct = v, pct-v
		case "exact", "amount":
			v := left
			if !last && left > int64(n-i) {
				v = rng.Int63n(left/int64(n-i)) + 1
			}
			row["amount"], left = v, left-v
		}
		out = append(out, row)
	}
	return mode, out
}

// step is one random thing someone does. neutral says it may not move money.
func (l *life) step(rng *rand.Rand) (neutral bool) {
	living := l.living()
	if len(living) == 0 {
		return true
	}
	me := living[rng.Intn(len(living))]
	any1 := l.people[rng.Intn(len(l.people))]
	if rng.Intn(12) == 0 {
		me = any1 // someone who may have left
	}
	key := uuid.NewString()
	twice := rng.Intn(6) == 0
	send := func(method, path string, body any) reply {
		if twice {
			// A retry after a lost answer, or the first still on its way.
			var wg sync.WaitGroup
			wg.Add(1)
			go func() { defer wg.Done(); l.send(me, method, path, key, body) }()
			defer wg.Wait()
		}
		return l.send(me, method, path, key, body)
	}
	expense := func() string { return l.one(rng, "SELECT id::text FROM expenses WHERE group_id = $1", l.g) }
	payment := func() string {
		return l.one(rng, "SELECT id::text FROM settlements WHERE group_id = $1 AND (status = 'pending' OR random() < 0.2)", l.g)
	}
	switch op := rng.Intn(100); {
	case op < 26: // spend
		total := amount(rng)
		body := map[string]any{"group_id": l.g, "payer_id": living[rng.Intn(len(living))].id, "amount": total,
			"description": "x" + key, "currency": l.currency(), "date": time.Now().UTC().Format(time.RFC3339)}
		if rng.Intn(5) == 0 {
			body["currency"], body["fx_rate"] = foreign[rng.Intn(len(foreign))], rng.Float64()*rng.Float64()*200
			body["split_mode"], body["splits"] = split(rng, living, total)
			if body["split_mode"] == "exact" || body["split_mode"] == "amount" {
				body["split_mode"] = "equal"
			}
		} else {
			body["split_mode"], body["splits"] = split(rng, living, total)
		}
		send("POST", "/expenses", body)
	case op < 42: // edit
		total := amount(rng)
		body := map[string]any{}
		if rng.Intn(2) == 0 {
			body["amount"] = total
		}
		if rng.Intn(4) == 0 {
			body["payer_id"] = living[rng.Intn(len(living))].id
		}
		if rng.Intn(5) == 0 {
			body["currency"], body["fx_rate"] = foreign[rng.Intn(len(foreign))], rng.Float64()*3
		}
		if rng.Intn(3) == 0 {
			body["amount"] = total
			body["split_mode"], body["splits"] = split(rng, living, total)
		}
		if rng.Intn(4) == 0 {
			body["notes"] = "n" + key
		}
		send("PATCH", "/expenses/"+expense(), body)
	case op < 48:
		send("DELETE", "/expenses/"+expense(), nil)
	case op < 54: // the split routes of older apps
		id := expense()
		sp := l.one(rng, "SELECT id::text FROM splits WHERE expense_id = $1", id)
		switch rng.Intn(3) {
		case 0:
			send("PATCH", "/expenses/"+id+"/splits/"+sp, map[string]any{"user_id": any1.id})
		case 1:
			send("DELETE", "/expenses/"+id+"/splits/"+sp, nil)
		case 2:
			send("POST", "/expenses/"+id+"/splits", map[string]any{"user_id": any1.id, "amount": amount(rng)})
		}
	case op < 63:
		other := l.people[rng.Intn(len(l.people))]
		from, to := me.id, other.id
		if rng.Intn(2) == 0 {
			from, to = to, from
		}
		send("POST", "/finance/settlements", map[string]any{"group_id": l.g, "from_user_id": from, "to_user_id": to, "amount": amount(rng)})
	case op < 72:
		me = l.counterparty(payment, &me)
		send("POST", "/finance/settlements/"+l.lastPayment()+"/"+[]string{"confirm", "confirm", "decline"}[rng.Intn(3)], nil)
	case op < 75:
		send("DELETE", "/finance/settlements/"+payment(), nil)
	case op < 80: // a repeating bill, due now
		total := amount(rng)
		body := map[string]any{"group_id": l.g, "payer_id": living[rng.Intn(len(living))].id, "amount": total, "description": "r" + key,
			"currency": l.currency(), "frequency": []string{"daily", "weekly", "monthly"}[rng.Intn(3)],
			"next_due": time.Now().UTC().Add(time.Hour).Format(time.RFC3339), "is_active": true}
		body["split_mode"], body["split_inputs"] = split(rng, living, total)
		if r := send("POST", "/recurring-expenses", body); r.status < 300 {
			l.exec("UPDATE recurring_expenses SET next_due = next_due - interval '3 days' WHERE description = $1", "r"+key)
		}
	case op < 83:
		jobs.NewRecurringExpenseJobWithDispatcher(l.s.pool, l.s.cnt.NotificationService(), logger.New("test", logger.WithLevel("error"))).Run()
	case op < 87:
		send("DELETE", "/groups/"+l.g+"/members/"+me.id.String(), nil)
		return true
	case op < 90:
		send("DELETE", "/groups/"+l.g+"/members/"+any1.id.String(), nil)
		return true
	case op < 93:
		send("POST", "/groups/"+l.g+"/members/"+any1.id.String()+"/restore", nil)
		return true
	case op < 96:
		var inv struct{ Code string }
		_ = json.Unmarshal(send("POST", "/groups/"+l.g+"/members", map[string]any{"role": "member"}).body, &inv)
		me, key, twice = any1, uuid.NewString(), rng.Intn(3) == 0
		send("POST", "/groups/join", map[string]any{"code": inv.Code})
		return true
	default: // a lost guest: "That was me", and a housemate's yes
		l.exec("UPDATE users SET is_guest = true, guest_last_seen_at = now() - interval '3 hours' WHERE id = $1", any1.id)
		send("POST", "/groups/"+l.g+"/members/"+any1.id.String()+"/claim", nil)
		me, key = living[rng.Intn(len(living))], uuid.NewString()
		send("POST", "/groups/"+l.g+"/members/"+any1.id.String()+"/claim/confirm", nil)
		l.exec("UPDATE users SET is_guest = false WHERE id = $1", any1.id)
	}
	return false
}

func (l *life) currency() string {
	var c string
	require.NoError(l.t, l.s.pool.QueryRow(context.Background(), "SELECT currency FROM groups WHERE id = $1", l.g).Scan(&c))
	return c
}

func (l *life) counterparty(pick func() string, me *person) person {
	id := pick()
	var from, to, by uuid.UUID
	if err := l.s.pool.QueryRow(context.Background(), "SELECT from_user_id, to_user_id, created_by FROM settlements WHERE id = $1", id).Scan(&from, &to, &by); err != nil {
		return *me
	}
	l.mu.Lock()
	l.log = append(l.log, "payment "+id)
	l.mu.Unlock()
	want := from
	if by == from {
		want = to
	}
	for _, p := range l.people {
		if p.id == want {
			return p
		}
	}
	return *me
}

func (l *life) lastPayment() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	for i := len(l.log) - 1; i >= 0; i-- {
		if len(l.log[i]) > 8 && l.log[i][:8] == "payment " {
			return l.log[i][8:]
		}
	}
	return uuid.NewString()
}

// balances are the household's nets, worked out here from the rows alone.
func (l *life) balances() map[string]int64 {
	out := map[string]int64{}
	rows, err := l.s.pool.Query(context.Background(), `
		SELECT u::text, SUM(a)::bigint FROM (
			SELECT payer_id u, base_amount a FROM expenses WHERE group_id = $1
			UNION ALL SELECT sp.user_id, -sp.amount FROM splits sp JOIN expenses e ON e.id = sp.expense_id WHERE e.group_id = $1
			UNION ALL SELECT from_user_id, amount FROM settlements WHERE group_id = $1 AND status = 'confirmed'
			UNION ALL SELECT to_user_id, -amount FROM settlements WHERE group_id = $1 AND status = 'confirmed'
		) x GROUP BY u`, l.g)
	require.NoError(l.t, err)
	defer rows.Close()
	for rows.Next() {
		var u string
		var a int64
		require.NoError(l.t, rows.Scan(&u, &a))
		if a != 0 {
			out[u] = a
		}
	}
	return out
}

func (l *life) problems() []string {
	ctx := context.Background()
	out := append([]string(nil), l.bad...)
	for _, q := range []string{
		`SELECT 'splits of ' || e.id || ' are ' || COALESCE(SUM(sp.amount), 0) || ' of ' || e.base_amount FROM expenses e LEFT JOIN splits sp ON sp.expense_id = e.id
			WHERE e.group_id = $1 GROUP BY e.id HAVING COALESCE(SUM(sp.amount), 0) <> e.base_amount OR COUNT(sp.id) = 0 OR MIN(sp.amount) <= 0 OR e.base_amount <= 0`,
		`SELECT 'person twice in ' || e.id FROM expenses e JOIN splits sp ON sp.expense_id = e.id WHERE e.group_id = $1 GROUP BY e.id, sp.user_id HAVING COUNT(*) > 1`,
		`SELECT 'split outside its household ' || sp.id FROM expenses e JOIN splits sp ON sp.expense_id = e.id WHERE e.group_id = $1 AND sp.group_id IS DISTINCT FROM e.group_id`,
		`SELECT 'payer share not settled in ' || e.id FROM expenses e JOIN splits sp ON sp.expense_id = e.id WHERE e.group_id = $1 AND sp.is_settled <> (sp.user_id = e.payer_id)`,
		`SELECT 'made twice: ' || description FROM expenses WHERE group_id = $1 AND description LIKE 'x%' GROUP BY description HAVING COUNT(*) > 1`,
		`SELECT 'repeating bill charged twice: ' || description || ' ' || date FROM expenses WHERE group_id = $1 AND description LIKE 'r%' GROUP BY description, date HAVING COUNT(*) > 1`,
		`SELECT 'money under a merged name ' || m.user_id FROM group_memberships m WHERE m.group_id = $1 AND m.merged_into IS NOT NULL AND (
			EXISTS (SELECT 1 FROM expenses e WHERE e.group_id = m.group_id AND m.user_id IN (e.payer_id, e.created_by))
			OR EXISTS (SELECT 1 FROM splits s JOIN expenses e ON e.id = s.expense_id WHERE e.group_id = m.group_id AND s.user_id = m.user_id)
			OR EXISTS (SELECT 1 FROM settlements s WHERE s.group_id = m.group_id AND m.user_id IN (s.from_user_id, s.to_user_id))
			OR EXISTS (SELECT 1 FROM recurring_expenses r WHERE r.group_id = m.group_id AND (r.payer_id = m.user_id OR r.split_inputs::text LIKE '%' || m.user_id || '%')))`,
		`SELECT 'payment to oneself ' || id FROM settlements WHERE group_id = $1 AND from_user_id = to_user_id`,
		`SELECT 'nobody lives here' FROM groups g WHERE g.id = $1 AND NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = g.id AND m.left_at IS NULL)`,
		`SELECT 'money of someone never here ' || x.u FROM (SELECT payer_id u FROM expenses WHERE group_id = $1 UNION SELECT s.user_id FROM splits s JOIN expenses e ON e.id = s.expense_id WHERE e.group_id = $1
			UNION SELECT from_user_id FROM settlements WHERE group_id = $1 UNION SELECT to_user_id FROM settlements WHERE group_id = $1) x
			WHERE NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = $1 AND m.user_id = x.u)`,
	} {
		rows, err := l.s.pool.Query(ctx, q, l.g)
		require.NoError(l.t, err)
		for rows.Next() {
			var line string
			require.NoError(l.t, rows.Scan(&line))
			out = append(out, line)
		}
		require.NoError(l.t, rows.Err())
	}
	living := l.living()
	if len(living) == 0 {
		return out
	}
	mine := l.balances()
	var sum struct {
		Balances []struct {
			UserID string `json:"user_id"`
			Total  int64
		}
		Reimbursements []struct {
			From   string `json:"from_user_id"`
			To     string `json:"to_user_id"`
			Amount int64
		}
	}
	r := l.send(living[0], "GET", "/finance/summary?group_id="+l.g, "", nil)
	if err := json.Unmarshal(r.body, &sum); err != nil || r.status != 200 {
		return append(out, fmt.Sprintf("summary: %d %s", r.status, r.body))
	}
	var total int64
	left := map[string]int64{}
	for _, b := range sum.Balances {
		total += b.Total
		left[b.UserID] = b.Total
		if b.Total != mine[b.UserID] {
			out = append(out, fmt.Sprintf("balance of %s is %d, the rows say %d", b.UserID, b.Total, mine[b.UserID]))
		}
	}
	for u, v := range mine {
		if left[u] != v {
			out = append(out, fmt.Sprintf("balance of %s is %d, the rows say %d", u, left[u], v))
		}
	}
	if total != 0 {
		out = append(out, fmt.Sprintf("balances add up to %d", total))
	}
	for _, p := range sum.Reimbursements {
		left[p.From] += p.Amount
		left[p.To] -= p.Amount
	}
	for u, v := range left {
		if v != 0 {
			out = append(out, fmt.Sprintf("after every suggested payment %s still has %d", u, v))
		}
	}
	return out
}

func newLife(t *testing.T, s *apiServer, people int) *life {
	l := &life{s: s, t: t}
	for i := 0; i < people; i++ {
		id, tok := s.user(t, fmt.Sprintf("P%d", i))
		l.people = append(l.people, person{id, tok})
	}
	l.g = idOf(t, l.send(l.people[0], "POST", "/groups", "", map[string]any{"name": "Life", "currency": "EUR", "time_zone": "Europe/Amsterdam"}), "group")
	var inv struct{ Code string }
	require.NoError(t, json.Unmarshal(l.send(l.people[0], "POST", "/groups/"+l.g+"/members", "", map[string]any{"role": "member"}).body, &inv))
	for _, p := range l.people[1 : people-people/4] {
		require.Less(t, l.send(p, "POST", "/groups/join", "", map[string]any{"code": inv.Code}).status, 300)
	}
	l.hangUp = runs("LIFE_HANGUPS", 0)
	return l
}

func runs(name string, def int) int {
	if n, err := strconv.Atoi(os.Getenv(name)); err == nil {
		return n
	}
	return def
}

// report fails with the household's last requests, so a seed's failure reads
// as the story that led to it.
func (l *life) report(problems []string, seed int64) {
	l.t.Helper()
	tail := l.log[max(0, len(l.log)-runs("LIFE_TAIL", 14)):]
	for _, p := range problems[:min(len(problems), 12)] {
		l.t.Errorf("seed %d: %s", seed, p)
	}
	for _, line := range tail {
		l.t.Log(line)
	}
	l.t.FailNow()
}

func TestMoneyAddsUpOneRequestAfterAnother(t *testing.T) {
	s := newAPIServer(t)
	for seed := int64(runs("LIFE_SEED", 1)); seed < int64(runs("LIFE_SEED", 1)+runs("LIFE_RUNS", 4)); seed++ {
		rng := rand.New(rand.NewSource(seed))
		l := newLife(t, s, []int{3, 7, 13}[seed%3])
		for i := 0; i < 150; i++ {
			before := l.balances()
			neutral := l.step(rng)
			after := l.balances()
			problems := l.problems()
			if neutral && fmt.Sprint(before) != fmt.Sprint(after) {
				problems = append(problems, fmt.Sprintf("someone coming or going moved money: %v -> %v", before, after))
			}
			if len(problems) > 0 {
				l.report(problems, seed)
			}
		}
	}
}

func TestMoneyAddsUpAllAtOnce(t *testing.T) {
	s := newAPIServer(t)
	for seed := int64(runs("LIFE_SEED", 1)); seed < int64(runs("LIFE_SEED", 1)+runs("LIFE_RUNS", 4)); seed++ {
		rng := rand.New(rand.NewSource(seed))
		l := newLife(t, s, []int{3, 5, 7}[seed%3])
		for i := 0; i < 25; i++ {
			var wg sync.WaitGroup
			for j := 0; j < 6; j++ {
				mine := rand.New(rand.NewSource(rng.Int63()))
				wg.Add(1)
				go func() {
					defer wg.Done()
					for k := 0; k < 3; k++ {
						l.step(mine)
					}
				}()
			}
			wg.Wait()
			if problems := l.problems(); len(problems) > 0 {
				l.report(problems, seed)
			}
		}
	}
}
