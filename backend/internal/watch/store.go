package watch

import (
	"context"
	"math/rand/v2"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/safego"
)

// DB is what the watch needs of the database.
type DB interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Begin(ctx context.Context) (pgx.Tx, error)
}

// Outage is one stretch of time something did not work.
type Outage struct {
	ID       uuid.UUID
	Service  Service
	Kind     Kind
	OpenedAt time.Time
	ClosedAt *time.Time
	// Still is set by ReadNow while a server finds it down: an outage stays
	// open for some minutes after the service answers again.
	Still bool
}

// Report tells a person about an outage: once when it opens, once (with
// ClosedAt) when it is over. False means it did not get out: it is told
// again later, by whichever server gets to it.
type Report func(Outage) bool

const (
	pace = 5 * time.Second
	// tellEvery is how often a server writes a state that did not change, and
	// freshFor how long another reads it before taking the server for gone.
	tellEvery = 90 * time.Second
	freshFor  = 5 * time.Minute
	// quietBefore an outage counts as over, so one that comes and goes is
	// one outage and two reports, not dozens.
	quietBefore = "10 minutes"
	// forgotten closes the outage of a service nobody has set up any more.
	forgotten = "30 minutes"
)

// Watcher keeps a board and the shared tables in step.
type Watcher struct {
	board  *Board
	gates  *Gates
	counts *Counts
	db     DB
	node   string
	report Report
	// lost is set while the tables cannot be reached, so it is said once.
	lost bool
}

// NewWatcher joins a board and its gates to the database. node is this
// process's own name; report may be nil.
func NewWatcher(db DB, board *Board, gates *Gates, report Report) *Watcher {
	return &Watcher{board: board, gates: gates, counts: hereCounts, db: db, node: uuid.NewString(), report: report}
}

// Run looks, tells and listens until ctx ends. It holds up nothing: a
// database that is away leaves the board working from what it sees itself.
func (w *Watcher) Run(ctx context.Context) {
	tick := time.NewTicker(pace)
	defer tick.Stop()
	for {
		_ = safego.Run("watch the services", func() { w.Step(ctx) })
		select {
		case <-ctx.Done():
			w.leave()
			return
		case <-w.board.changed:
		case <-tick.C:
		}
	}
}

// leave takes this server's view back, so a deploy leaves no ghost that
// keeps an outage open.
func (w *Watcher) leave() {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	if w.gates != nil {
		_ = w.gates.flush(ctx, w.db)
	}
	_ = w.counts.flush(ctx, w.db)
	_, _ = w.db.Exec(ctx, "DELETE FROM service_states WHERE node = $1", w.node)
}

// Step is one round: run the checks that are due, tell the other servers
// what changed, hear what they say, open and close outages, report.
func (w *Watcher) Step(ctx context.Context) {
	w.board.look(ctx)
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	err := w.share(ctx)
	if err == nil && w.gates != nil {
		err = w.gates.flush(ctx, w.db)
	}
	if err == nil {
		err = w.counts.flush(ctx, w.db)
	}
	if err == nil {
		err = w.settle(ctx)
	}
	if err == nil {
		err = w.tell(ctx)
	}
	if err != nil && ctx.Err() == nil && !w.lost {
		log.Warn().Err(err).Msg("what is known of the outside services cannot be shared; this server goes on alone")
	}
	w.lost = err != nil
}

// share writes what changed here and reads what the other servers say.
func (w *Watcher) share(ctx context.Context) error {
	b := w.board
	type line struct {
		s        Service
		t        told
		ok, fail *float64 // seconds ago: every time stored is the database's
	}
	var lines []line
	b.mu.Lock()
	now := b.now()
	ago := func(t time.Time) *float64 {
		if t.IsZero() {
			return nil
		}
		s := now.Sub(t).Seconds()
		return &s
	}
	for s, e := range b.entries {
		if !e.inUse {
			continue
		}
		t := told{e.down, e.kind, min(e.row, 100), !e.lastOK.IsZero()}
		if t == e.told && now.Sub(e.toldAt) < tellEvery {
			continue
		}
		lines = append(lines, line{s, t, ago(e.lastOK), ago(e.lastFail)})
	}
	b.mu.Unlock()

	if len(lines) > 0 {
		var services, kinds []string
		var downs []bool
		var rows []int
		var oks, fails []*float64
		for _, l := range lines {
			services, downs, kinds = append(services, string(l.s)), append(downs, l.t.down), append(kinds, string(l.t.kind))
			rows, oks, fails = append(rows, l.t.row), append(oks, l.ok), append(fails, l.fail)
		}
		if _, err := w.db.Exec(ctx, `
			INSERT INTO service_states (service, node, down, kind, failures, last_ok_at, last_fail_at, seen_at)
			SELECT s, $1, d, k, f, now() - make_interval(secs => o), now() - make_interval(secs => x), now()
			FROM unnest($2::text[], $3::bool[], $4::text[], $5::int[], $6::float8[], $7::float8[]) AS t(s, d, k, f, o, x)
			ORDER BY s
			ON CONFLICT (service, node) DO UPDATE SET down = EXCLUDED.down, kind = EXCLUDED.kind,
				failures = EXCLUDED.failures, last_ok_at = EXCLUDED.last_ok_at,
				last_fail_at = EXCLUDED.last_fail_at, seen_at = EXCLUDED.seen_at`,
			w.node, services, downs, kinds, rows, oks, fails); err != nil {
			return err
		}
		b.mu.Lock()
		for _, l := range lines {
			e := b.entries[l.s]
			e.told, e.toldAt = l.t, now
		}
		b.mu.Unlock()
	}

	rows, err := w.db.Query(ctx, `
		SELECT service, kind, extract(epoch FROM now() - last_fail_at)::float8 FROM service_states
		WHERE down AND node <> $1 AND seen_at > now() - make_interval(secs => $2) AND last_fail_at IS NOT NULL`,
		w.node, freshFor.Seconds())
	if err != nil {
		return err
	}
	type said struct {
		Service string
		Kind    string
		Ago     float64
	}
	others, err := pgx.CollectRows(rows, pgx.RowToStructByPos[said])
	if err != nil {
		return err
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	for _, e := range b.entries {
		e.elseDown = ""
	}
	for _, o := range others {
		if kind := Kind(o.Kind); kind.shared() {
			e := b.entry(Service(o.Service))
			e.elseDown, e.elseAt = kind, now.Add(-time.Duration(o.Ago*float64(time.Second)))
		}
	}
	return nil
}

// settle opens an outage for what is down here and closes those that are
// over: working again for a while, or not set up any more.
func (w *Watcher) settle(ctx context.Context) error {
	for _, v := range w.board.Views() {
		if !v.Down {
			continue
		}
		if _, err := w.db.Exec(ctx, `
			INSERT INTO outages (service, kind, opened_at, last_fail_at)
			VALUES ($1, $2, now() - make_interval(secs => $3), now() - make_interval(secs => $4))
			ON CONFLICT (service) WHERE closed_at IS NULL DO UPDATE SET kind = EXCLUDED.kind,
				last_fail_at = greatest(outages.last_fail_at, EXCLUDED.last_fail_at)
			WHERE outages.kind <> EXCLUDED.kind OR outages.last_fail_at < EXCLUDED.last_fail_at`,
			string(v.Service), string(v.Kind), w.board.now().Sub(v.Since).Seconds(), w.board.now().Sub(v.LastFail).Seconds()); err != nil {
			return err
		}
	}
	// Two servers, one of which cannot get through: the outage stays until
	// that one can. A server that is gone no longer counts.
	_, err := w.db.Exec(ctx, `
		UPDATE outages o SET closed_at = now()
		WHERE o.closed_at IS NULL AND o.service NOT LIKE 'gate\_%'
		AND NOT EXISTS (SELECT 1 FROM service_states s WHERE s.service = o.service AND s.down
			AND s.seen_at > now() - make_interval(secs => $1))
		AND ((o.last_fail_at < now() - $2::interval
				AND EXISTS (SELECT 1 FROM service_states s WHERE s.service = o.service AND s.last_ok_at > o.last_fail_at
					AND s.seen_at > now() - make_interval(secs => $1)))
			OR (o.last_fail_at < now() - $3::interval
				AND NOT EXISTS (SELECT 1 FROM service_states s WHERE s.service = o.service
					AND s.seen_at > now() - make_interval(secs => $1))))`,
		freshFor.Seconds(), quietBefore, forgotten)
	return err
}

// tell sends the reports still owed. One server takes each for a minute; a
// report that does not get out is owed until it does.
func (w *Watcher) tell(ctx context.Context) error {
	if w.report == nil {
		return nil
	}
	rows, err := w.db.Query(ctx, `
		UPDATE outages SET report_lease = now() + interval '1 minute'
		WHERE id IN (SELECT id FROM outages
			WHERE (reported_at IS NULL OR (closed_at IS NOT NULL AND end_reported_at IS NULL))
			AND (report_lease IS NULL OR report_lease < now())
			ORDER BY opened_at LIMIT 5 FOR UPDATE SKIP LOCKED)
		RETURNING id, service, kind, opened_at, closed_at, reported_at IS NULL`)
	if err != nil {
		return err
	}
	type owed struct {
		Outage
		Opening bool
	}
	list, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (owed, error) {
		var o owed
		err := row.Scan(&o.ID, &o.Service, &o.Kind, &o.OpenedAt, &o.ClosedAt, &o.Opening)
		return o, err
	})
	if err != nil {
		return err
	}
	for _, o := range list {
		column := "end_reported_at"
		if o.Opening {
			column = "reported_at"
			o.ClosedAt = nil
		}
		if !w.report(o.Outage) {
			continue
		}
		if _, err := w.db.Exec(ctx, "UPDATE outages SET "+column+" = now(), report_lease = NULL WHERE id = $1", o.ID); err != nil {
			return err
		}
	}
	return nil
}

// Now is everything down at this moment, for the status page, the doctor
// and monitoring. Heard is when any server last wrote its state: with none
// lately, nobody is watching.
type Now struct {
	Open  []Outage
	Heard *time.Time
}

// Watched reports whether a server has looked lately.
func (n Now) Watched() bool { return n.Heard != nil && time.Since(*n.Heard) < freshFor }

// ReadNow reads what is down now from the shared tables, so a command run
// beside the server sees what the server sees.
func ReadNow(ctx context.Context, db interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}) (Now, error) {
	var n Now
	if err := db.QueryRow(ctx, "SELECT max(seen_at) FROM service_states").Scan(&n.Heard); err != nil {
		return n, err
	}
	rows, err := db.Query(ctx, `
		SELECT id, service, kind, opened_at, closed_at, service LIKE 'gate\_%' OR EXISTS (
			SELECT 1 FROM service_states s WHERE s.service = o.service AND s.down
			AND s.seen_at > now() - make_interval(secs => $1))
		FROM outages o WHERE closed_at IS NULL ORDER BY opened_at`, freshFor.Seconds())
	if err != nil {
		return n, err
	}
	n.Open, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (Outage, error) {
		var o Outage
		err := row.Scan(&o.ID, &o.Service, &o.Kind, &o.OpenedAt, &o.ClosedAt, &o.Still)
		return o, err
	})
	return n, err
}

// Every spreads a check's pace by a fifth, so two servers started together
// do not ask at the same moment for ever.
func Every(d time.Duration) time.Duration {
	return d + time.Duration(rand.Int64N(int64(d)/5+1))
}
