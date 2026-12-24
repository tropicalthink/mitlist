package watch

import (
	"context"
	"hash/maphash"
	"math"
	"sort"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
)

// A Gate is a way in that people use all the time, so "nobody gets through"
// is never normal: signing in, starting as a guest, a phone keeping its
// session. No single failure says anything (people mistype, robots try), so
// what is watched is the share that gets through, against what is usual for
// that gate.
type Gate string

const (
	GateGuestPhone    Gate = "guest_phone"
	GateGuestWeb      Gate = "guest_web"
	GateEmailProven   Gate = "email_proven"
	GateSignInPass    Gate = "signin_password"
	GateSignInGoogle  Gate = "signin_google"
	GateSignInApple   Gate = "signin_apple"
	GateRefresh       Gate = "refresh"
	GateUpload        Gate = "upload"
	GatePush          Gate = "push"
	gatePrefix             = "gate_"
	gateCloseFraction      = 0.5
)

// Service is the name a gate's outage goes under.
func (g Gate) Service() Service { return Service(gatePrefix + string(g)) }

// usual is the share expected to get through before a gate has a history.
var usual = map[Gate]float64{
	GateGuestPhone: 0.85, GateGuestWeb: 0.75, GateEmailProven: 0.6,
	GateSignInPass: 0.7, GateSignInGoogle: 0.8, GateSignInApple: 0.8,
	GateRefresh: 0.95, GateUpload: 0.9, GatePush: 0.85,
}

const (
	// alarmAt is where a gate's score calls a person. The score adds up the
	// evidence that a fifth of the usual share gets through rather than the
	// usual share (a CUSUM of log likelihood ratios), so with everything as
	// usual an alarm is expected at most once in e^alarmAt people, about
	// 22,000: years, on a service with tens of people a day.
	alarmAt = 10.0
	// scoreCap lets a gate that works again show it within a few people.
	scoreCap = alarmAt + 1
	// collapsed is the share of the usual that counts as nobody.
	collapsed = 0.2
	// leastUsual keeps a gate that has long been broken, or mostly tried by
	// robots, from making that the usual.
	leastUsual, mostUsual = 0.3, 0.95
	// priorWeight is how many people the starting guess is worth.
	priorWeight = 20
	// silentAfter is how many people should have come by before nobody at
	// all counts as silence. Twice what chance alone needs, as people come
	// in households and weeks differ.
	silentAfter = 25.0

	secondThoughts = 10 * time.Minute
	oncePer        = 6 * time.Hour
	maxTriers      = 20_000
)

// Gates counts who got through. A person who fails and then gets in within
// ten minutes got in, and one person counts once in six hours, so neither a
// typo nor somebody trying all night moves a gate. Who they were stays in this
// process's memory as a salted hash and is never written anywhere.
type Gates struct {
	mu     sync.Mutex
	now    func() time.Time
	seed   maphash.Seed
	triers map[trier]*tries
	ready  map[Gate]*tally
}

type trier struct {
	gate Gate
	who  uint64
}

type tries struct {
	at      time.Time
	failed  bool // waiting for second thoughts
	counted bool
}

type tally struct{ passed, failed int }

// NewGates returns an empty count.
func NewGates() *Gates {
	return &Gates{now: time.Now, seed: maphash.MakeSeed(), triers: map[trier]*tries{}, ready: map[Gate]*tally{}}
}

var hereGates = NewGates()

// HereGates is the process's own count.
func HereGates() *Gates { return hereGates }

// Tried records on the process's count that who tried a gate, and whether
// they got through. who tells two people apart and nothing else.
func Tried(g Gate, who string, through bool) { hereGates.Tried(g, who, through) }

// Tried records that who tried a gate, and whether they got through.
func (g *Gates) Tried(gate Gate, who string, through bool) {
	key := trier{gate, maphash.String(g.seed, who)}
	g.mu.Lock()
	defer g.mu.Unlock()
	now := g.now()
	t := g.triers[key]
	if t != nil && t.counted && now.Sub(t.at) < oncePer {
		return
	}
	if t == nil || t.counted {
		if len(g.triers) >= maxTriers {
			g.sweep(now)
			if len(g.triers) >= maxTriers {
				return // a flood is not people
			}
		}
		t = &tries{at: now}
		g.triers[key] = t
	}
	if through {
		t.counted, t.failed, t.at = true, false, now
		g.count(gate).passed++
		return
	}
	t.failed = true
}

func (g *Gates) count(gate Gate) *tally {
	c := g.ready[gate]
	if c == nil {
		c = &tally{}
		g.ready[gate] = c
	}
	return c
}

// sweep counts the failures nobody took back and forgets who is long gone.
func (g *Gates) sweep(now time.Time) {
	for key, t := range g.triers {
		if t.failed && !t.counted && now.Sub(t.at) >= secondThoughts {
			t.counted, t.failed, t.at = true, false, now
			g.count(key.gate).failed++
		}
		if t.counted && now.Sub(t.at) >= oncePer {
			delete(g.triers, key)
		}
	}
}

// flush adds the counts to the shared ones and judges the gates they are of.
func (g *Gates) flush(ctx context.Context, db DB, leaving bool) error {
	g.mu.Lock()
	g.sweep(g.now())
	ready := g.ready
	g.ready = map[Gate]*tally{}
	g.mu.Unlock()
	gates := make([]Gate, 0, len(ready))
	for gate := range ready {
		gates = append(gates, gate)
	}
	sort.Slice(gates, func(i, j int) bool { return gates[i] < gates[j] })
	for i, gate := range gates {
		if err := g.add(ctx, db, gate, *ready[gate]); err != nil {
			// Not lost: counted again with the next round.
			g.mu.Lock()
			for _, left := range gates[i:] {
				c := g.count(left)
				c.passed += ready[left].passed
				c.failed += ready[left].failed
			}
			g.mu.Unlock()
			return err
		}
	}
	return nil
}

func (g *Gates) add(ctx context.Context, db DB, gate Gate, t tally) error {
	tx, err := db.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(ctx)) }()
	var score float64
	// The row's lock keeps two servers from judging the same gate at once.
	if err := tx.QueryRow(ctx, `
		INSERT INTO gate_states (gate, last_tried_at, last_passed_at) VALUES ($1, now(), CASE WHEN $2 > 0 THEN now() END)
		ON CONFLICT (gate) DO UPDATE SET last_tried_at = now(),
			last_passed_at = COALESCE(EXCLUDED.last_passed_at, gate_states.last_passed_at)
		RETURNING score`, string(gate), t.passed).Scan(&score); err != nil {
		return err
	}
	var failedThisHour int
	if err := tx.QueryRow(ctx, `
		INSERT INTO gate_counts (gate, hour, passed, failed) VALUES ($1, date_trunc('hour', now()), $2, $3)
		ON CONFLICT (gate, hour) DO UPDATE SET passed = gate_counts.passed + EXCLUDED.passed,
			failed = gate_counts.failed + EXCLUDED.failed
		RETURNING failed`, string(gate), t.passed, t.failed).Scan(&failedThisHour); err != nil {
		return err
	}
	// What is usual is read from before today, and from before an outage.
	var passed, tried float64
	if err := tx.QueryRow(ctx, `
		SELECT COALESCE(sum(passed), 0)::float8, COALESCE(sum(passed + failed), 0)::float8 FROM gate_counts
		WHERE gate = $1 AND hour > now() - interval '28 days'
		AND hour < COALESCE((SELECT opened_at FROM outages WHERE service = $2 AND closed_at IS NULL), now()) - interval '24 hours'`,
		string(gate), string(gate.Service())).Scan(&passed, &tried); err != nil {
		return err
	}
	t.failed = believable(t.failed, failedThisHour-t.failed, tried/(28*24))
	score = nextScore(score, usualShare(gate, passed, tried), t)
	if _, err := tx.Exec(ctx, "UPDATE gate_states SET score = $2 WHERE gate = $1", string(gate), score); err != nil {
		return err
	}
	switch {
	case score >= alarmAt:
		err = openGate(ctx, tx, gate, Nobody)
	case score <= alarmAt*gateCloseFraction && t.passed > 0:
		_, err = tx.Exec(ctx, "UPDATE outages SET closed_at = now() WHERE service = $1 AND closed_at IS NULL", string(gate.Service()))
	}
	if err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func openGate(ctx context.Context, tx pgx.Tx, gate Gate, kind Kind) error {
	_, err := tx.Exec(ctx, `
		INSERT INTO outages (service, kind, opened_at)
		SELECT $1, $2, COALESCE((SELECT last_passed_at FROM gate_states WHERE gate = $3), now())
		ON CONFLICT (service) WHERE closed_at IS NULL DO UPDATE SET last_fail_at = now(), kind = EXCLUDED.kind`,
		string(gate.Service()), string(kind), string(gate))
	return err
}

// usualShare is the share that usually gets through, from history and, while
// there is little of it, the starting guess.
func usualShare(gate Gate, passed, tried float64) float64 {
	guess, ok := usual[gate]
	if !ok {
		guess = 0.7
	}
	p := (passed + guess*priorWeight) / (tried + priorWeight)
	return math.Min(math.Max(p, leastUsual), mostUsual)
}

// believable is how many of an hour's failures are taken for people, given
// how many come in a usual hour. Robots come in bursts, from many addresses;
// people do not, so a burst may not say in an hour what takes people several.
func believable(failed, before int, perHour float64) int {
	most := int(math.Max(3, math.Ceil(3*perHour)))
	return max(0, min(failed, most-before))
}

// nextScore adds what t says about whether far fewer than the usual share p
// get through.
func nextScore(score, p float64, t tally) float64 {
	low := p * collapsed
	perFail := math.Log((1 - low) / (1 - p))
	perPass := math.Log(low / p)
	for range min(t.failed, 1000) {
		score = math.Min(score+perFail, scoreCap)
	}
	for range min(t.passed, 1000) {
		score = math.Max(score+perPass, 0)
	}
	return score
}

// isSilent reports whether nobody trying for so many hours is no accident at
// a gate that many people a day usually try.
func isSilent(perDay, hours float64) bool {
	return hours >= 24 && perDay*hours/24 >= silentAfter
}

// Silence looks for gates people have stopped coming to altogether, among
// those open on this server. It runs every hour.
func Silence(ctx context.Context, db DB, open []Gate) error {
	names := make([]string, len(open))
	services := make([]string, len(open))
	for i, g := range open {
		names[i], services[i] = string(g), string(g.Service())
	}
	// A way in that was switched off on purpose is not silent.
	if _, err := db.Exec(ctx, `UPDATE outages SET closed_at = now()
		WHERE closed_at IS NULL AND service LIKE 'gate\_%' AND NOT service = ANY($1)`, services); err != nil {
		return err
	}
	rows, err := db.Query(ctx, `
		SELECT s.gate, extract(epoch FROM now() - s.last_tried_at)::float8 / 3600,
			COALESCE(sum(c.passed + c.failed), 0)::float8 / 28,
			COALESCE(extract(epoch FROM s.last_tried_at - min(c.hour)), 0)::float8 / 86400
		FROM gate_states s LEFT JOIN gate_counts c ON c.gate = s.gate
			AND c.hour > s.last_tried_at - interval '28 days' AND c.hour <= s.last_tried_at
		WHERE s.last_tried_at IS NOT NULL AND s.gate = ANY($1) GROUP BY s.gate, s.last_tried_at`, names)
	if err != nil {
		return err
	}
	type quiet struct {
		Gate                string
		Hours, PerDay, Days float64
	}
	list, err := pgx.CollectRows(rows, pgx.RowToStructByPos[quiet])
	if err != nil {
		return err
	}
	for _, q := range list {
		if q.Days < 14 || !isSilent(q.PerDay, q.Hours) {
			continue
		}
		tx, err := db.Begin(ctx)
		if err != nil {
			return err
		}
		if err = openGate(ctx, tx, Gate(q.Gate), Silent); err == nil {
			err = tx.Commit(ctx)
		}
		_ = tx.Rollback(context.WithoutCancel(ctx))
		if err != nil {
			return err
		}
	}
	return nil
}
