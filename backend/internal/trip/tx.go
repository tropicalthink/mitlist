package trip

import (
	"context"
	"errors"
	"strconv"

	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// tx is a transaction whose begin (and savepoints) go out with the first
// statement after them, and whose last statements can go out with its commit
// (Finish): each would be a round trip that waits for nothing.
type tx struct {
	conn *pgxpool.Conn
	// owed goes out with the next statement, before it.
	owed   []Statement
	saves  int
	begun  bool // something was sent
	asks   bool // its writes still wait for the permit (Hold)
	writes bool // Later owes a write
	closed bool
}

func begin(ctx context.Context, pool *pgxpool.Pool) (pgx.Tx, error) {
	conn, err := pool.Acquire(ctx)
	if err != nil {
		return nil, err
	}
	t := &tx{conn: conn, owed: []Statement{{SQL: "begin"}}}
	if unhurried(ctx) {
		t.owed = append(t.owed, Statement{SQL: relax})
	}
	return t, nil
}

// Hold begins a transaction that is decided by what it reads, with rows held
// against others from the start: locks (SELECT … FOR UPDATE) go out in front
// of what reads ask, all of it in one round trip. It does not wait for the
// permit to write (WritesAfter); the transaction's first write does, or its
// commit. Whoever holds must end it soon.
func (d *DB) Hold(ctx context.Context, locks []Statement, reads func(open pgx.Tx) []func(context.Context) error) (pgx.Tx, error) {
	if m := asOne(ctx); m != nil {
		return nil, m.party.one.breakOff(errOwnTx)
	}
	open, err := begin(ctx, d.pool)
	if err != nil {
		return nil, err
	}
	t := open.(*tx)
	t.asks = true
	t.owed = append(t.owed, locks...)
	Pause(ctx, func() { err = TogetherIn(ctx, t, reads(t)...) })
	if err != nil {
		_ = t.Rollback(context.WithoutCancel(ctx))
		return nil, err
	}
	return t, nil
}

// may waits for the permit before the transaction's first write.
func (t *tx) may(ctx context.Context) error {
	if !t.asks {
		return nil
	}
	if err := allowed(ctx); err != nil {
		return err
	}
	t.asks = false
	return nil
}

func (t *tx) Conn() *pgx.Conn { return t.conn.Conn() }

func (t *tx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if t.closed {
		return pgconn.CommandTag{}, pgx.ErrTxClosed
	}
	if len(t.owed) == 0 && t.together(ctx) == nil && !t.asks {
		return t.conn.Exec(ctx, sql, args...)
	}
	rows, err := t.Query(ctx, sql, args...)
	if err != nil {
		return pgconn.CommandTag{}, err
	}
	rows.Close()
	return rows.CommandTag(), rows.Err()
}

func (t *tx) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	if t.closed {
		return refused{err: pgx.ErrTxClosed}, pgx.ErrTxClosed
	}
	if t.writes || !readsOnly(sql) {
		if err := t.may(ctx); err != nil {
			return refused{err: err}, err
		}
	}
	if m := t.together(ctx); m != nil {
		return m.askInOne(ctx, sql, args)
	}
	if !canBatch(args) {
		if err := t.pay(ctx); err != nil {
			return refused{err: err}, err
		}
	}
	if len(t.owed) == 0 {
		return t.conn.Query(ctx, sql, args...)
	}
	b, owed := t.withOwed()
	b.Queue(sql, args...)
	return lastOf(t.conn.SendBatch(ctx, b), owed)
}

// withOwed is a batch of what is owed.
func (t *tx) withOwed() (b *pgx.Batch, owed []Statement) {
	b = &pgx.Batch{}
	for _, s := range t.owed {
		b.Queue(s.SQL, s.Args...)
	}
	owed, t.owed, t.begun = t.owed, nil, true
	return b, owed
}

// lastOf reads the answers of the first statements and gives the rows of the
// next, the last one.
func lastOf(results pgx.BatchResults, first []Statement) (pgx.Rows, error) {
	for _, s := range first {
		if err := s.read(results); err != nil {
			_ = results.Close()
			return refused{err: err}, err
		}
	}
	rows, err := results.Query()
	if err != nil {
		_ = results.Close()
		return refused{err: err}, err
	}
	return &finalRows{Rows: rows, results: results}, nil
}

func (t *tx) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	rows, err := t.Query(ctx, sql, args...)
	return row{rows, err}
}

// pay sends what is owed by itself.
func (t *tx) pay(ctx context.Context) error {
	owed := t.owed
	t.owed = nil
	for _, s := range owed {
		t.begun = true
		if err := s.Run(ctx, t.conn.Conn()); err != nil {
			return err
		}
	}
	return nil
}

func (t *tx) Commit(ctx context.Context) error { return t.finish(ctx, nil) }

func (t *tx) finish(ctx context.Context, last []Statement) error {
	if t.closed {
		return pgx.ErrTxClosed
	}
	if !t.begun && !t.writes && len(last) == 0 {
		t.close()
		return nil
	}
	if t.writes || len(last) > 0 {
		if err := t.may(ctx); err != nil {
			return err
		}
	}
	var tag pgconn.CommandTag
	var err error
	if len(t.owed)+len(last) == 0 {
		tag, err = t.conn.Exec(ctx, "commit")
	} else {
		b, owed := t.withOwed()
		for _, s := range last {
			b.Queue(s.SQL, s.Args...)
		}
		b.Queue("commit")
		results := t.conn.SendBatch(ctx, b)
		for _, s := range append(owed, last...) {
			if err = s.read(results); err != nil {
				break
			}
		}
		if err == nil {
			tag, err = results.Exec()
		}
		if closing := results.Close(); err == nil {
			err = closing
		}
	}
	if err != nil {
		// Still open when a statement failed: the caller's Rollback ends it.
		if t.conn.Conn().PgConn().TxStatus() == 'I' {
			t.close()
		}
		return err
	}
	t.close()
	if tag.String() == "ROLLBACK" {
		return pgx.ErrTxCommitRollback
	}
	return nil
}

func (t *tx) Rollback(ctx context.Context) error {
	if t.closed {
		return pgx.ErrTxClosed
	}
	var err error
	if t.begun {
		if _, err = t.conn.Exec(ctx, "rollback"); err != nil {
			// What state it is in nobody knows.
			_ = t.conn.Conn().Close(ctx)
		}
	}
	t.close()
	return err
}

func (t *tx) close() {
	t.closed = true
	t.conn.Release()
}

func (t *tx) Begin(ctx context.Context) (pgx.Tx, error) {
	if t.closed {
		return nil, pgx.ErrTxClosed
	}
	if m := t.together(ctx); m != nil {
		return nil, m.party.one.breakOff(errOwnTx)
	}
	t.saves++
	name := "sp_" + strconv.Itoa(t.saves)
	t.owed = append(t.owed, Statement{SQL: "savepoint " + name})
	return &nested{tx: t, name: name}, nil
}

func (t *tx) CopyFrom(ctx context.Context, table pgx.Identifier, columns []string, from pgx.CopyFromSource) (int64, error) {
	if t.closed {
		return 0, pgx.ErrTxClosed
	}
	if err := t.may(ctx); err != nil {
		return 0, err
	}
	if err := t.pay(ctx); err != nil {
		return 0, err
	}
	return t.conn.CopyFrom(ctx, table, columns, from)
}

func (t *tx) SendBatch(ctx context.Context, b *pgx.Batch) pgx.BatchResults {
	if t.closed {
		return noResults{pgx.ErrTxClosed}
	}
	if len(t.owed) == 0 {
		return t.conn.SendBatch(ctx, b)
	}
	all, owed := t.withOwed()
	all.QueuedQueries = append(all.QueuedQueries, b.QueuedQueries...)
	results := t.conn.SendBatch(ctx, all)
	for _, s := range owed {
		if err := s.read(results); err != nil {
			_ = results.Close()
			return noResults{err}
		}
	}
	return results
}

func (t *tx) Prepare(ctx context.Context, name, sql string) (*pgconn.StatementDescription, error) {
	if t.closed {
		return nil, pgx.ErrTxClosed
	}
	if err := t.pay(ctx); err != nil {
		return nil, err
	}
	return t.conn.Conn().Prepare(ctx, name, sql)
}

// LargeObjects is not for a tx: nothing here keeps any.
func (t *tx) LargeObjects() pgx.LargeObjects { panic("trip: no large objects") }

// nested is a savepoint.
type nested struct {
	*tx
	name string
	done bool
}

func (n *nested) end(ctx context.Context, how string) error {
	if n.done {
		return pgx.ErrTxClosed
	}
	n.done = true
	if last := len(n.owed) - 1; last >= 0 && n.owed[last].SQL == "savepoint "+n.name {
		n.owed = n.owed[:last] // nothing happened in it
		return nil
	}
	_, err := n.tx.Exec(ctx, how+n.name)
	return err
}

func (n *nested) Commit(ctx context.Context) error   { return n.end(ctx, "release savepoint ") }
func (n *nested) Rollback(ctx context.Context) error { return n.end(ctx, "rollback to savepoint ") }

// finalRows are the last answer of a batch, which ends with them.
type finalRows struct {
	pgx.Rows
	results pgx.BatchResults
	ended   bool
	err     error
}

func (r *finalRows) end() {
	if !r.ended {
		r.ended = true
		r.err = r.results.Close()
	}
}

func (r *finalRows) Next() bool {
	if r.Rows.Next() {
		return true
	}
	r.end()
	return false
}

func (r *finalRows) Close() {
	r.Rows.Close()
	r.end()
}

func (r *finalRows) Err() error {
	if err := r.Rows.Err(); err != nil {
		return err
	}
	return r.err
}

type noResults struct{ err error }

func (n noResults) Exec() (pgconn.CommandTag, error) { return pgconn.CommandTag{}, n.err }
func (n noResults) Query() (pgx.Rows, error)         { return refused{err: n.err}, n.err }
func (n noResults) QueryRow() pgx.Row                { return refused{err: n.err} }
func (n noResults) Close() error                     { return n.err }

// Statement is one to be sent with others.
type Statement struct {
	SQL  string
	Args []any
	// Else is the error when the statement refuses: a Check that does not
	// hold, a Some that changes nothing.
	Else error
	// Scan reads its first row. What follows it, the commit too, may have
	// happened by then: a row that can be missing needs a Some or a Check.
	Scan func(pgx.Row) error
	// Rows reads all its rows, instead of Scan.
	Rows func(pgx.Rows) error
}

// Check is a statement that ends its transaction with refusal unless cond, an
// SQL condition, holds: what comes after it, the commit too, can be sent
// along with it instead of waiting for its answer.
func Check(refusal error, cond string, args ...any) Statement {
	return Statement{SQL: "SELECT 1 / (CASE WHEN " + cond + " THEN 1 ELSE 0 END)", Args: args, Else: refusal}
}

// Some is a change that ends its transaction with refusal when it changes no
// row. change is an INSERT, UPDATE or DELETE without RETURNING.
func Some(refusal error, change string, args ...any) Statement {
	return Statement{SQL: "WITH changed AS (" + change + " RETURNING 1) SELECT 1 / count(*) FROM changed", Args: args, Else: refusal}
}

// Exactly is a statement that ends its transaction with refusal unless it
// answers n rows (at least one), which read then reads. sql is a SELECT, or a
// change that RETURNs what it changed.
func Exactly(refusal error, n int, read func(pgx.Rows) error, sql string, args ...any) Statement {
	return Statement{
		SQL: "WITH got AS (" + sql + ") SELECT got.* FROM (SELECT 1 / (CASE WHEN count(*) = " + strconv.Itoa(n) +
			" THEN 1 ELSE 0 END) AS so FROM got) AS counted LEFT JOIN got ON true WHERE counted.so = 1",
		Args: args, Else: refusal, Rows: read,
	}
}

// told is what err, the statement's own, means.
func (s Statement) told(err error) error {
	var pgErr *pgconn.PgError
	if s.Else != nil && errors.As(err, &pgErr) && pgErr.Code == pgerrcode.DivisionByZero {
		return s.Else
	}
	return err
}

// read takes the statement's answer, the next of results.
func (s Statement) read(results pgx.BatchResults) error {
	if s.Rows != nil {
		return s.readAll(results.Query())
	}
	if s.Scan != nil {
		return s.told(s.Scan(results.QueryRow()))
	}
	_, err := results.Exec()
	return s.told(err)
}

func (s Statement) readAll(rows pgx.Rows, err error) error {
	if err != nil {
		return s.told(err)
	}
	defer rows.Close()
	if err := s.Rows(rows); err != nil {
		return s.told(err)
	}
	rows.Close()
	return s.told(rows.Err())
}

// Run sends the statement by itself.
func (s Statement) Run(ctx context.Context, db interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}) error {
	if s.Rows != nil {
		return s.readAll(db.Query(ctx, s.SQL, s.Args...))
	}
	if s.Scan != nil {
		return s.told(s.Scan(db.QueryRow(ctx, s.SQL, s.Args...)))
	}
	_, err := db.Exec(ctx, s.SQL, s.Args...)
	return s.told(err)
}

// Ask sends b's statements in one round trip where open can (a transaction of
// a DB) and else asks each when its answer is read.
func Ask(ctx context.Context, open pgx.Tx, b *pgx.Batch) pgx.BatchResults {
	switch open.(type) {
	case *tx, *nested:
		return open.SendBatch(ctx, b)
	}
	return &oneByOne{ctx: ctx, tx: open, left: b.QueuedQueries}
}

type oneByOne struct {
	ctx  context.Context
	tx   pgx.Tx
	left []*pgx.QueuedQuery
	err  error
}

func (o *oneByOne) next() *pgx.QueuedQuery {
	q := o.left[0]
	o.left = o.left[1:]
	return q
}

func (o *oneByOne) Exec() (tag pgconn.CommandTag, err error) {
	q := o.next()
	tag, o.err = o.tx.Exec(o.ctx, q.SQL, q.Arguments...)
	return tag, o.err
}

func (o *oneByOne) Query() (rows pgx.Rows, err error) {
	q := o.next()
	rows, o.err = o.tx.Query(o.ctx, q.SQL, q.Arguments...)
	return rows, o.err
}

func (o *oneByOne) QueryRow() pgx.Row {
	q := o.next()
	return o.tx.QueryRow(o.ctx, q.SQL, q.Arguments...)
}

// Close leaves what was not read unasked: whoever stops early rolls back.
func (o *oneByOne) Close() error { return o.err }

// Later adds a write to a transaction nobody waits for: it goes out with the
// next statement, or the commit, and that one tells if it failed.
func Later(ctx context.Context, open pgx.Tx, sql string, args ...any) error {
	return Owe(ctx, open, Statement{SQL: sql, Args: args})
}

// Owe is Later for whole statements.
func Owe(ctx context.Context, open pgx.Tx, statements ...Statement) error {
	if n, ok := open.(*nested); ok {
		open = n.tx
	}
	for _, s := range statements {
		t, ok := open.(*tx)
		if !ok || !canBatch(s.Args) {
			if err := s.Run(ctx, open); err != nil {
				return err
			}
			continue
		}
		if t.closed {
			return pgx.ErrTxClosed
		}
		t.owed, t.writes = append(t.owed, s), true
	}
	return nil
}

// Finish sends a transaction's last statements and its commit in one round
// trip, for writes that need nothing of each other's answers. If one fails
// nothing is saved and the transaction is still to be rolled back.
func Finish(ctx context.Context, open pgx.Tx, last ...Statement) error {
	if t, ok := open.(*tx); ok {
		return t.finish(ctx, last)
	}
	for _, s := range last {
		if err := s.Run(ctx, open); err != nil {
			return err
		}
	}
	return open.Commit(ctx)
}

// Save makes statements one transaction, sent in one round trip with its
// commit. Nothing is saved when any of them fails or refuses.
func Save(ctx context.Context, db interface {
	Begin(ctx context.Context) (pgx.Tx, error)
}, statements ...Statement) error {
	open, err := db.Begin(ctx)
	if err != nil {
		return err
	}
	defer open.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	return Finish(ctx, open, statements...)
}

// TogetherIn is Together within an open transaction: what fns ask of it goes
// out together, in their order, so a lock in the first is held when the
// others read. On a transaction that is not a DB's they run one by one.
func TogetherIn(ctx context.Context, open pgx.Tx, fns ...func(context.Context) error) error {
	if n, ok := open.(*nested); ok {
		open = n.tx
	}
	t, ok := open.(*tx)
	if !ok {
		for _, fn := range fns {
			if err := fn(ctx); err != nil {
				return err
			}
		}
		return nil
	}
	if t.closed {
		return pgx.ErrTxClosed
	}
	if t.together(ctx) != nil {
		return Together(ctx, fns...) // with the ones it was asked among
	}
	one := &oneTx{ctx: ctx, tx: t, broken: errBroke, settled: make([]bool, len(fns))}
	p := &party{moving: len(fns), one: one}
	err := p.run(ctx, fns, one.done(p))
	if why := one.failed(); why != nil {
		return why
	}
	return err
}

// errBroke is what the functions of a TogetherIn are told once one of their
// statements has failed; the caller hears why.
var errBroke = errors.New("trip: the transaction broke off")

// together is ctx's function when it is one of a TogetherIn on t.
func (t *tx) together(ctx context.Context) *traveller {
	if m := asOne(ctx); m != nil && m.party.one.tx == t {
		return m
	}
	return nil
}

// relax lets a transaction's commit return before it is on disk here or on
// the standby.
const relax = "SELECT set_config('synchronous_commit', 'off', true)"

type unhurriedKey struct{}

// Unhurried is for writes nobody was promised: those made with the returned
// context may be lost if the database's server dies within the next moments.
// A later ordinary commit saves them too.
func Unhurried(ctx context.Context) context.Context {
	return context.WithValue(ctx, unhurriedKey{}, true)
}

func unhurried(ctx context.Context) bool { return ctx.Value(unhurriedKey{}) != nil }
