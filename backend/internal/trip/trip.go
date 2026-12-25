// Package trip sends the queries of one request that do not depend on each
// other to Postgres together, in one round trip.
//
// The database can be on another machine 10 ms away, where ten queries one
// after another cost a request 100 ms and ten sent together cost it 10. The
// code that reads stays as it was: each function given to Together runs on
// its own goroutine and reads through its repositories. Whenever every one of
// them waits for an answer (or has finished), what they asked goes out as one
// batch on one connection, and each is handed its rows in turn.
//
// Only reads travel together, and one write with them when it says so
// (WriteRow): a batch is one transaction, so an error in it undoes a write,
// and the write is then asked again on its own. Exec, Begin and every other
// write go out by themselves.
package trip

import (
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"sync/atomic"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/internal/safego"
)

// DB is a connection pool whose queries can travel together. Outside
// Together it is the pool.
type DB struct{ pool *pgxpool.Pool }

// New makes a DB of pool.
func New(pool *pgxpool.Pool) *DB { return &DB{pool: pool} }

// Pool is the pool itself, for what never travels together.
func (d *DB) Pool() *pgxpool.Pool { return d.pool }

func (d *DB) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if err := allowed(ctx); err != nil {
		return pgconn.CommandTag{}, err
	}
	if m := asOne(ctx); m != nil {
		rows, err := m.askInOne(ctx, sql, args)
		if err != nil {
			return pgconn.CommandTag{}, err
		}
		rows.Close()
		return rows.CommandTag(), rows.Err()
	}
	if !unhurried(ctx) || !canBatch(args) {
		return d.pool.Exec(ctx, sql, args...)
	}
	rows, err := relaxed(ctx, d.pool, sql, args)
	if err != nil {
		return pgconn.CommandTag{}, err
	}
	rows.Close()
	return rows.CommandTag(), rows.Err()
}

// relaxed asks a writing statement as a transaction of its own (a batch is
// one) whose commit nobody waits for.
func relaxed(ctx context.Context, pool *pgxpool.Pool, sql string, args []any) (pgx.Rows, error) {
	b := &pgx.Batch{}
	b.Queue(relax)
	b.Queue(sql, args...)
	return lastOf(pool.SendBatch(ctx, b), []Statement{{SQL: relax}})
}

func (d *DB) Begin(ctx context.Context) (pgx.Tx, error) {
	if err := allowed(ctx); err != nil {
		return nil, err
	}
	if m := asOne(ctx); m != nil {
		return nil, m.party.one.breakOff(errOwnTx)
	}
	return begin(ctx, d.pool)
}

func (d *DB) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	reads := readsOnly(sql)
	if !reads {
		if err := allowed(ctx); err != nil {
			return refused{err: err}, err
		}
	}
	if m := asOne(ctx); m != nil {
		return m.askInOne(ctx, sql, args)
	}
	if !reads && unhurried(ctx) && canBatch(args) {
		return relaxed(ctx, d.pool, sql, args)
	}
	m := travellerOf(ctx)
	if m == nil || !reads || m.reading.Load() != nil || !canBatch(args) {
		return d.pool.Query(ctx, sql, args...)
	}
	return m.party.ask(ctx, m, d.pool, sql, args, false)
}

func (d *DB) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	rows, err := d.Query(ctx, sql, args...)
	return row{rows, err}
}

// WriteRow is QueryRow for a statement that writes and may travel with what
// else is asked at that moment. It does not wait for WritesAfter: whoever
// uses it knows what it is asked beside. Its Scan returns once the write is
// saved.
func (d *DB) WriteRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if m := asOne(ctx); m != nil {
		return row{nil, m.party.one.breakOff(errOwnTx)} // it would end a transaction
	}
	return d.writeRow(ctx, "", sql, args)
}

// WriteRowOr is WriteRow that asks ahead instead of sql when a change is
// saved in the same batch (Ahead): what fits the change's own transaction.
// Both take args.
func (d *DB) WriteRowOr(ctx context.Context, ahead, sql string, args ...any) pgx.Row {
	return d.writeRow(ctx, ahead, sql, args)
}

func (d *DB) writeRow(ctx context.Context, ahead, sql string, args []any) pgx.Row {
	m := travellerOf(ctx)
	if m == nil || m.reading.Load() != nil || !canBatch(args) {
		return d.pool.QueryRow(ctx, sql, args...)
	}
	q := &question{ctx: ctx, pool: d.pool, sql: sql, args: args, writes: true, ahead: ahead, turn: make(chan struct{})}
	rows, err := m.party.askAll(q, m)
	return writtenRow{row{rows, err}, q}
}

// writtenRow is asked again by itself when the change it was sent with was
// not saved: that undid it as well.
type writtenRow struct {
	row
	q *question
}

func (w writtenRow) Scan(dest ...any) error {
	err := w.row.Scan(dest...)
	if t := w.q.trip; t != nil && t.undone && !w.q.alone {
		return w.q.pool.QueryRow(w.q.ctx, w.q.sql, w.q.args...).Scan(dest...)
	}
	return err
}

type firstKey struct{}

// First is for a read that says how far the others with it got: what is asked
// with the returned context goes at the front of its batch, so that what the
// others see is at least as new.
func First(ctx context.Context) context.Context { return context.WithValue(ctx, firstKey{}, true) }

type permitKey struct{}

// permit is what a request's writes wait for.
type permit struct {
	given func(context.Context) error
	proof func() []Statement
}

// WritesAfter holds back everything that writes with the returned context
// until given has answered, and refuses it with given's error: reads may
// run ahead of the check whether the request is allowed at all, writes not.
// A permit ctx already needs is asked first.
//
// proof stands in for given within the transaction of a change that does not
// wait for it (Ahead): statements that refuse whenever given would. It
// answers nil when there are none, and is nil itself when there never are.
func WritesAfter(ctx context.Context, given func(context.Context) error, proof func() []Statement) context.Context {
	if proof == nil {
		proof = func() []Statement { return nil }
	}
	p := &permit{given: given, proof: proof}
	if first, ok := ctx.Value(permitKey{}).(*permit); ok {
		p.given = func(ctx context.Context) error {
			if err := first.given(ctx); err != nil {
				return err
			}
			return given(ctx)
		}
		p.proof = func() []Statement {
			a, b := first.proof(), proof()
			if len(a) == 0 || len(b) == 0 {
				return nil
			}
			return append(a, b...)
		}
	}
	return context.WithValue(ctx, permitKey{}, p)
}

// Permitted waits for ctx's permit to write: nil when it is given or none is
// needed. Whoever changes something outside the database asks it first.
func Permitted(ctx context.Context) error { return allowed(ctx) }

func allowed(ctx context.Context) error {
	if p, ok := ctx.Value(permitKey{}).(*permit); ok && p != nil {
		return p.given(ctx)
	}
	return nil
}

// readsOnly reports whether a statement is a SELECT that changes nothing.
// What it does not know is a write.
func readsOnly(sql string) bool {
	sql = strings.TrimLeft(sql, " \t\r\n")
	for strings.HasPrefix(sql, "--") {
		_, rest, _ := strings.Cut(sql, "\n")
		sql = strings.TrimLeft(rest, " \t\r\n")
	}
	if len(sql) < 6 {
		return false
	}
	if strings.EqualFold(sql[:6], "SELECT") {
		return true
	}
	if !strings.EqualFold(sql[:4], "WITH") {
		return false
	}
	for _, writes := range []string{"INSERT INTO", "UPDATE ", "DELETE FROM", "insert into", "update ", "delete from"} {
		if strings.Contains(sql, writes) {
			return false
		}
	}
	return true
}

// refused is the empty answer to a statement that was not allowed.
type refused struct {
	pgx.Rows
	err error
}

func (r refused) Close()            {}
func (r refused) Next() bool        { return false }
func (r refused) Err() error        { return r.err }
func (r refused) Scan(...any) error { return r.err }

// canBatch is false for arguments a batch does not take.
func canBatch(args []any) bool {
	if len(args) == 0 {
		return true
	}
	switch args[0].(type) {
	case pgx.QueryExecMode, pgx.QueryResultFormats, pgx.QueryResultFormatsByOID:
		return false
	}
	return true
}

type row struct {
	rows pgx.Rows
	err  error
}

// Scan is pgx's own for one row.
func (r row) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	defer r.rows.Close()
	if !r.rows.Next() {
		if err := r.rows.Err(); err != nil {
			return err
		}
		if a, ok := r.rows.(*answer); ok && a.q.writes && a.q.trip.end != nil {
			return a.q.trip.end
		}
		return pgx.ErrNoRows
	}
	if err := r.rows.Scan(dest...); err != nil {
		return err
	}
	r.rows.Close()
	if a, ok := r.rows.(*answer); ok && a.q.writes && r.rows.Err() == nil {
		return a.q.trip.end // whether it was saved
	}
	return r.rows.Err()
}

// party is the functions of one request that travel together.
type party struct {
	mu sync.Mutex
	// moving is how many of them are at work: neither waiting for others nor
	// done. When as many queries wait as that, nobody is left to ask more.
	moving int
	queue  []*question
	// one is the transaction all of it is, for AsOne.
	one *oneTx
}

// traveller is one function of a party.
type traveller struct {
	party *party
	// rank is its place among the functions of AsOne.
	rank int
	// reading is the answer it has not read to its end; what it asks
	// meanwhile goes to the pool, as the others wait for it to finish.
	reading atomic.Pointer[answer]
}

type travellerKey struct{}

func travellerOf(ctx context.Context) *traveller {
	m, _ := ctx.Value(travellerKey{}).(*traveller)
	return m
}

func (p *party) join(ctx context.Context) (context.Context, *traveller) {
	m := &traveller{party: p}
	if of := travellerOf(ctx); of != nil && of.party == p {
		m.rank = of.rank
	}
	return context.WithValue(ctx, travellerKey{}, m), m
}

// Start lets what ctx's request asks travel together with what Beside starts
// next to it. end says the request is over: what is asked after that goes out
// at once.
func Start(ctx context.Context) (_ context.Context, end func()) {
	p := &party{moving: 1}
	ctx, _ = p.join(ctx)
	return ctx, func() { p.change(-1) }
}

// Alone is for work that outlives the request ctx is of: what it asks
// travels with nobody, and its writes wait for no permit.
func Alone(ctx context.Context) context.Context {
	ctx = context.WithValue(context.WithoutCancel(ctx), travellerKey{}, (*traveller)(nil))
	return context.WithValue(ctx, permitKey{}, (*permit)(nil))
}

// In is values, asking in ctx's place: for a context prepared before its
// function was started.
func In(ctx, values context.Context) context.Context {
	return context.WithValue(values, travellerKey{}, travellerOf(ctx))
}

// Pause runs wait, which waits for something else than the database: what
// the others ask does not wait for this function meanwhile.
func Pause(ctx context.Context, wait func()) {
	if m := travellerOf(ctx); m != nil {
		m.party.change(-1)
		defer m.party.change(1)
	}
	wait()
}

// Travels reports whether what is asked with ctx can travel with others.
func Travels(ctx context.Context) bool { return travellerOf(ctx) != nil }

// Together runs fns at the same time and returns once all are done, with the
// first error in their order: put the check that decides before the reads it
// decides about, and return none of what was read when it fails. Every
// function is given a context of its own to ask with. A panic in one is an
// error.
func Together(ctx context.Context, fns ...func(context.Context) error) error {
	if len(fns) == 0 {
		return nil
	}
	if m := asOne(ctx); m != nil && m.reading.Load() != nil {
		return m.party.one.breakOff(errReading)
	}
	var p *party
	if m := travellerOf(ctx); m != nil && m.reading.Load() == nil {
		// The functions go in their caller's place, who waits for them.
		p = m.party
		p.change(len(fns) - 1)
	} else {
		p = &party{moving: len(fns)}
	}
	return p.run(ctx, fns, nil)
}

// run runs the party's fns, one place in it taken for each, and returns once
// all are done. done hears of each that is.
func (p *party) run(ctx context.Context, fns []func(context.Context) error, done func(i int)) error {
	errs := make([]error, len(fns))
	var wg sync.WaitGroup
	var left atomic.Int32
	left.Store(int32(len(fns)))
	for i, fn := range fns {
		wg.Go(func() {
			own, m := p.join(ctx)
			if done != nil {
				m.rank = i
			}
			if panicked := safego.Run("read together", func() { errs[i] = fn(own) }); panicked != nil {
				errs[i] = panicked
			}
			m.leave()
			if done != nil {
				done(i)
			}
			// The last one leaves its place to the caller.
			if left.Add(-1) > 0 {
				p.change(-1)
			}
		})
	}
	wg.Wait()
	for _, err := range errs {
		if err != nil {
			return err
		}
	}
	return nil
}

// Beside runs fn next to ctx's request (see Start), its queries travelling
// with the request's own. wait returns once fn is done.
func Beside(ctx context.Context, fn func(context.Context)) (wait func(context.Context)) {
	m := travellerOf(ctx)
	if m == nil {
		fn(ctx)
		return func(context.Context) {}
	}
	p := m.party
	p.change(1)
	done := make(chan struct{})
	go func() {
		own, m := p.join(ctx)
		defer func() {
			m.leave()
			close(done)
			p.change(-1)
		}()
		_ = safego.Run("read beside the request", func() { fn(own) })
	}()
	return func(ctx context.Context) {
		select {
		case <-done:
			return
		default:
		}
		if m := travellerOf(ctx); m != nil && m.party == p {
			p.change(-1)
			defer p.change(1)
		}
		<-done
	}
}

// leave closes what a function left open, so the ones behind it get theirs.
func (m *traveller) leave() {
	if a := m.reading.Load(); a != nil {
		a.Close()
	}
}

// change adds n to the functions at work and sends what waits if nobody else
// is left to ask.
func (p *party) change(n int) {
	p.mu.Lock()
	p.moving += n
	batch := p.dueLocked()
	p.mu.Unlock()
	p.send(batch)
}

func (p *party) send(batch []*question) {
	if p.one != nil {
		p.one.send(batch)
		return
	}
	send(batch)
}

func (p *party) dueLocked() []*question {
	if len(p.queue) == 0 || len(p.queue) < p.moving {
		return nil
	}
	batch := p.queue
	p.queue = nil
	if p.one != nil {
		batch, p.queue = p.one.inOrder(batch)
	}
	return batch
}

// question is a query waiting to go out, then for its answer.
type question struct {
	ctx  context.Context
	pool *pgxpool.Pool
	sql  string
	args []any
	// writes: it goes last, and is done when the batch is.
	writes bool
	// turn is closed when rows and err are its to read, or alone is set.
	turn chan struct{}
	rows pgx.Rows
	err  error
	// alone: it has to be asked again on its own, as the batch broke off.
	alone bool
	trip  *journey
	place int
	// rank is its function's, and changes says that it writes, in AsOne.
	rank    int
	changes bool
	// ahead is asked instead of sql in a batch that carries a change.
	ahead string
	// change makes it a change sent ahead: these, instead of sql.
	change []Statement
}

func (p *party) ask(ctx context.Context, m *traveller, pool *pgxpool.Pool, sql string, args []any, writes bool) (pgx.Rows, error) {
	q := &question{ctx: ctx, pool: pool, sql: sql, args: args, writes: writes, turn: make(chan struct{})}
	return p.askAll(q, m)
}

// askAll puts q in the queue and waits for its answer.
func (p *party) askAll(q *question, m *traveller) (pgx.Rows, error) {
	p.mu.Lock()
	p.queue = append(p.queue, q)
	batch := p.dueLocked()
	p.mu.Unlock()
	p.send(batch)
	<-q.turn
	if q.alone {
		return q.pool.Query(q.ctx, q.sql, q.args...)
	}
	if q.err != nil {
		return q.rows, q.err
	}
	a := &answer{Rows: q.rows, q: q, m: m}
	m.reading.Store(a)
	return a, nil
}

// journey is one batch on its way.
type journey struct {
	questions []*question
	results   pgx.BatchResults
	// home gives back what the journey was made with.
	home func()
	// one is the transaction it is a part of, if any.
	one *oneTx
	// end is how the batch's transaction ended.
	end error
	// undone: the batch carried a change, and for that nothing it wrote was
	// saved.
	undone bool
}

// send asks batch's questions together. One question is asked as ever, on
// its own.
func send(batch []*question) {
	batch, change := writeLast(batch)
	if len(batch) == 0 {
		return
	}
	if len(batch) == 1 && !change {
		batch[0].alone = true
		close(batch[0].turn)
		return
	}
	first := batch[0]
	// The batch lives as long as its longest-lived question: one function
	// giving up does not take the others' answers with it.
	ctx, cancel := together(batch)
	conn, err := first.pool.Acquire(ctx)
	if err != nil {
		cancel()
		for _, q := range batch {
			// Each asks alone, and hears for itself what is wrong.
			q.alone = true
			close(q.turn)
		}
		return
	}
	b := &pgx.Batch{}
	for _, q := range batch {
		switch {
		case q.change != nil:
			for _, s := range q.change {
				b.Queue(s.SQL, s.Args...)
			}
		case change && q.ahead != "":
			b.Queue(q.ahead, q.args...)
		default:
			b.Queue(q.sql, q.args...)
		}
	}
	setOut(&journey{questions: batch, results: conn.SendBatch(ctx, b), home: func() {
		conn.Release()
		cancel()
	}})
}

func setOut(t *journey) {
	for i, q := range t.questions {
		q.trip, q.place = t, i
	}
	t.pass(0)
}

// writeLast moves what is to go First to a batch's front, its write to its
// end, and a change behind that; a
// second write goes alone, and so does one that cannot go with the change.
func writeLast(batch []*question) (_ []*question, changes bool) {
	var write, change *question
	reads := make([]*question, 0, len(batch))
	alone := func(q *question) {
		q.alone = true
		close(q.turn)
	}
	for _, q := range batch {
		switch {
		case q.change != nil && change == nil:
			change = q
		case q.change != nil:
			alone(q)
		case !q.writes && q.ctx.Value(firstKey{}) != nil:
			reads = slices.Insert(reads, 0, q)
		case !q.writes:
			reads = append(reads, q)
		case write == nil:
			write = q
		default:
			alone(q)
		}
	}
	if write != nil {
		if change != nil && write.ahead == "" {
			alone(write)
		} else {
			reads = append(reads, write)
		}
	}
	if change != nil {
		reads = append(reads, change)
	}
	return reads, change != nil
}

// together is a context that ends when every question's has.
func together(batch []*question) (context.Context, context.CancelFunc) {
	ctx, cancel := context.WithCancel(context.WithoutCancel(batch[0].ctx))
	var mu sync.Mutex
	left := len(batch)
	stops := make([]func() bool, len(batch))
	for i, q := range batch {
		stops[i] = context.AfterFunc(q.ctx, func() {
			mu.Lock()
			left--
			over := left == 0
			mu.Unlock()
			if over {
				cancel()
			}
		})
	}
	return ctx, func() {
		for _, stop := range stops {
			stop()
		}
		cancel()
	}
}

// pass hands question i its answer; past the last one the journey is over.
func (t *journey) pass(i int) {
	if i == len(t.questions) {
		t.end = t.results.Close()
		if t.home != nil {
			t.home()
		}
		if t.one != nil && t.end != nil {
			_ = t.one.breakOff(t.end)
		}
		return
	}
	q := t.questions[i]
	if q.change != nil {
		t.save(q)
		return
	}
	rows, err := t.results.Query()
	if err != nil {
		t.breakOff(i, rows, err)
		return
	}
	q.rows = rows
	close(q.turn)
}

// breakOff ends a journey on which question i could not be answered: an
// error of one query ends a batch, whoever's it was. If Postgres said so,
// nothing of this and the later questions was done, and each is asked alone,
// so every function hears of its own errors only. If the connection went,
// they are all told.
func (t *journey) breakOff(i int, rows pgx.Rows, err error) {
	var said *pgconn.PgError
	again := errors.As(err, &said) || pgconn.SafeToRetry(err)
	_ = t.results.Close()
	if last := t.questions[len(t.questions)-1]; last.change != nil {
		t.undone = again
	}
	if t.home != nil {
		t.home()
	}
	if t.one != nil {
		again, err = false, t.one.breakOff(err)
		rows = refused{err: err}
	}
	for _, q := range t.questions[i:] {
		q.alone = again
		if !again {
			q.rows, q.err = rows, err
		}
		close(q.turn)
	}
}

// answer is the rows of a question that travelled; the next one's turn comes
// when they are read or closed.
type answer struct {
	pgx.Rows
	q    *question
	m    *traveller
	read bool
}

func (a *answer) Next() bool {
	if a.Rows.Next() {
		return true
	}
	a.done()
	return false
}

func (a *answer) Close() {
	a.Rows.Close()
	a.done()
}

func (a *answer) done() {
	if a.read {
		return
	}
	a.read = true
	a.m.reading.CompareAndSwap(a, nil)
	if err := a.Rows.Err(); err != nil {
		a.q.trip.breakOff(a.q.place+1, a.Rows, err)
		return
	}
	a.q.trip.pass(a.q.place + 1)
}
