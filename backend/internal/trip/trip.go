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
	return d.pool.Exec(ctx, sql, args...)
}

func (d *DB) Begin(ctx context.Context) (pgx.Tx, error) {
	if err := allowed(ctx); err != nil {
		return nil, err
	}
	return d.pool.Begin(ctx)
}

func (d *DB) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	reads := readsOnly(sql)
	if !reads {
		if err := allowed(ctx); err != nil {
			return refused{err: err}, err
		}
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
	m := travellerOf(ctx)
	if m == nil || m.reading.Load() != nil || !canBatch(args) {
		return d.pool.QueryRow(ctx, sql, args...)
	}
	rows, err := m.party.ask(ctx, m, d.pool, sql, args, true)
	return row{rows, err}
}

type permitKey struct{}

// WritesAfter holds back everything that writes with the returned context
// until permit has answered, and refuses it with permit's error: reads may
// run ahead of the check whether the request is allowed at all, writes not.
func WritesAfter(ctx context.Context, permit func(context.Context) error) context.Context {
	return context.WithValue(ctx, permitKey{}, permit)
}

func allowed(ctx context.Context) error {
	if permit, ok := ctx.Value(permitKey{}).(func(context.Context) error); ok {
		return permit(ctx)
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
}

// traveller is one function of a party.
type traveller struct {
	party *party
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
	var p *party
	if m := travellerOf(ctx); m != nil && m.reading.Load() == nil {
		// The functions go in their caller's place, who waits for them.
		p = m.party
		p.change(len(fns) - 1)
	} else {
		p = &party{moving: len(fns)}
	}
	errs := make([]error, len(fns))
	var wg sync.WaitGroup
	var left atomic.Int32
	left.Store(int32(len(fns)))
	for i, fn := range fns {
		wg.Go(func() {
			own, m := p.join(ctx)
			if panicked := safego.Run("read together", func() { errs[i] = fn(own) }); panicked != nil {
				errs[i] = panicked
			}
			m.leave()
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
	send(batch)
}

func (p *party) dueLocked() []*question {
	if len(p.queue) == 0 || len(p.queue) < p.moving {
		return nil
	}
	batch := p.queue
	p.queue = nil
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
}

func (p *party) ask(ctx context.Context, m *traveller, pool *pgxpool.Pool, sql string, args []any, writes bool) (pgx.Rows, error) {
	q := &question{ctx: ctx, pool: pool, sql: sql, args: args, writes: writes, turn: make(chan struct{})}
	p.mu.Lock()
	p.queue = append(p.queue, q)
	batch := p.dueLocked()
	p.mu.Unlock()
	send(batch)
	<-q.turn
	if q.alone {
		return pool.Query(ctx, sql, args...)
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
	conn      *pgxpool.Conn
	results   pgx.BatchResults
	cancel    context.CancelFunc
	// end is how the batch's transaction ended.
	end error
}

// send asks batch's questions together. One question is asked as ever, on
// its own.
func send(batch []*question) {
	batch = writeLast(batch)
	if len(batch) == 0 {
		return
	}
	if len(batch) == 1 {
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
		b.Queue(q.sql, q.args...)
	}
	t := &journey{questions: batch, conn: conn, results: conn.SendBatch(ctx, b), cancel: cancel}
	for i, q := range batch {
		q.trip, q.place = t, i
	}
	t.pass(0)
}

// writeLast moves a batch's write to its end; a second write goes alone.
func writeLast(batch []*question) []*question {
	var write *question
	reads := make([]*question, 0, len(batch))
	for _, q := range batch {
		switch {
		case !q.writes:
			reads = append(reads, q)
		case write == nil:
			write = q
		default:
			q.alone = true
			close(q.turn)
		}
	}
	if write != nil {
		reads = append(reads, write)
	}
	return reads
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
		t.conn.Release()
		t.cancel()
		return
	}
	q := t.questions[i]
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
	t.conn.Release()
	t.cancel()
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
