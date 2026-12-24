package trip

import (
	"context"
	"strconv"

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

func (t *tx) Conn() *pgx.Conn { return t.conn.Conn() }

func (t *tx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if t.closed {
		return pgconn.CommandTag{}, pgx.ErrTxClosed
	}
	if len(t.owed) == 0 {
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
	if !canBatch(args) {
		if err := t.pay(ctx); err != nil {
			return refused{err: err}, err
		}
	}
	if len(t.owed) == 0 {
		return t.conn.Query(ctx, sql, args...)
	}
	b, n := t.withOwed()
	b.Queue(sql, args...)
	return lastOf(t.conn.SendBatch(ctx, b), n)
}

// withOwed is a batch of what is owed, n statements.
func (t *tx) withOwed() (b *pgx.Batch, n int) {
	b = &pgx.Batch{}
	for _, s := range t.owed {
		b.Queue(s.SQL, s.Args...)
	}
	t.owed, t.begun = nil, true
	return b, b.Len()
}

// lastOf reads past the first n answers and gives the rows of the next, the
// last one.
func lastOf(results pgx.BatchResults, n int) (pgx.Rows, error) {
	for range n {
		if _, err := results.Exec(); err != nil {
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
		if _, err := t.conn.Exec(ctx, s.SQL, s.Args...); err != nil {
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
	var tag pgconn.CommandTag
	var err error
	if len(t.owed)+len(last) == 0 {
		tag, err = t.conn.Exec(ctx, "commit")
	} else {
		b, _ := t.withOwed()
		for _, s := range last {
			b.Queue(s.SQL, s.Args...)
		}
		b.Queue("commit")
		results := t.conn.SendBatch(ctx, b)
		for range b.Len() {
			if tag, err = results.Exec(); err != nil {
				break
			}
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

func (t *tx) Begin(context.Context) (pgx.Tx, error) {
	if t.closed {
		return nil, pgx.ErrTxClosed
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
	all, n := t.withOwed()
	all.QueuedQueries = append(all.QueuedQueries, b.QueuedQueries...)
	results := t.conn.SendBatch(ctx, all)
	for range n {
		if _, err := results.Exec(); err != nil {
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
	if n, ok := open.(*nested); ok {
		open = n.tx
	}
	t, ok := open.(*tx)
	if !ok || !canBatch(args) {
		_, err := open.Exec(ctx, sql, args...)
		return err
	}
	if t.closed {
		return pgx.ErrTxClosed
	}
	t.owed, t.writes = append(t.owed, Statement{SQL: sql, Args: args}), true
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
		if _, err := open.Exec(ctx, s.SQL, s.Args...); err != nil {
			return err
		}
	}
	return open.Commit(ctx)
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
