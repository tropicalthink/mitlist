package trip

import (
	"context"
	"errors"
	"slices"
	"sync"

	"github.com/jackc/pgx/v5"
)

// AsOne runs fns like Together, everything they ask being one transaction:
// a hundred small changes cost a few round trips and one commit instead of a
// round trip and a commit each. What they write is written in their order.
//
// It is all or nothing. When a statement fails, a function returns an error
// or opens a transaction of its own, nothing is saved, everything asked from
// then on is answered with broken, and AsOne says why: the caller then runs
// them one by one, so each hears of its own errors. So nothing outside the
// database may happen in fns before AsOne has returned nil.
//
// follows says which function's change another has to see: follows[i] is the
// one before fns[i], or -1; what fns[i] asks goes out behind that one's
// change. It is nil when none does. last gives the statements that go out
// with the commit, once every function is done.
func (d *DB) AsOne(ctx context.Context, broken error, last func() []Statement, follows []int, fns ...func(context.Context) error) error {
	if err := allowed(ctx); err != nil {
		return err
	}
	open, err := begin(ctx, d.pool)
	if err != nil {
		return err
	}
	t := open.(*tx)
	one := &oneTx{ctx: ctx, tx: t, broken: broken, settled: make([]bool, len(fns)), follows: follows}
	p := &party{moving: len(fns), one: one}
	err = p.run(ctx, fns, one.done(p))
	if why := one.failed(); why != nil {
		err = why
	}
	if err == nil {
		err = t.finish(ctx, last())
	}
	if err != nil {
		// The request may be over; the connection goes back clean all the same.
		_ = t.Rollback(context.WithoutCancel(ctx))
	}
	return err
}

// errOwnTx ends an AsOne in which a function wants a transaction of its own.
var errOwnTx = errors.New("trip: a transaction inside AsOne")

// errReading ends an AsOne in which a function asks something before it has
// read the last answer: there is only the one connection.
var errReading = errors.New("trip: a question while reading an answer inside AsOne")

// oneTx is the transaction of an AsOne. Its party's mutex guards settled;
// the connection is only touched by whoever's turn it is.
type oneTx struct {
	ctx context.Context
	tx  *tx
	// settled are the functions that have written or are done.
	settled []bool
	follows []int // see AsOne
	// why it broke off, and what its functions are told then.
	mu     sync.Mutex
	why    error
	broken error
}

// done notes that one of p's functions has ended.
func (o *oneTx) done(p *party) func(i int) {
	return func(i int) {
		p.mu.Lock()
		o.settled[i] = true
		p.mu.Unlock()
	}
}

// breakOff ends the transaction for all its functions, and answers what they
// are told.
func (o *oneTx) breakOff(why error) error {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.why == nil {
		o.why = why
	}
	return o.broken
}

func (o *oneTx) failed() error {
	o.mu.Lock()
	defer o.mu.Unlock()
	return o.why
}

// asOne is ctx's function when it is one of an AsOne.
func asOne(ctx context.Context) *traveller {
	if m := travellerOf(ctx); m != nil && m.party.one != nil {
		return m
	}
	return nil
}

func (m *traveller) askInOne(ctx context.Context, sql string, args []any) (pgx.Rows, error) {
	why := errOwnTx
	if m.reading.Load() != nil {
		why = errReading
	} else if canBatch(args) {
		return m.party.askAll(&question{
			ctx: ctx, sql: sql, args: args, turn: make(chan struct{}),
			rank: m.rank, changes: !readsOnly(sql),
		}, m)
	}
	err := m.party.one.breakOff(why)
	return refused{err: err}, err
}

// inOrder picks what of batch goes out now, in the functions' order. A write
// waits while a function before its own may still write, and everything of a
// function until the one it follows has written.
func (o *oneTx) inOrder(batch []*question) (now, later []*question) {
	slices.SortStableFunc(batch, func(a, b *question) int { return a.rank - b.rank })
	first := 0 // the first function that may still write
	for _, q := range batch {
		for first < len(o.settled) && o.settled[first] {
			first++
		}
		waits := q.rank < len(o.follows) && o.follows[q.rank] >= 0 && !o.settled[o.follows[q.rank]]
		if waits || q.changes && q.rank > first {
			later = append(later, q)
			continue
		}
		if q.changes {
			o.settled[q.rank] = true
		}
		now = append(now, q)
	}
	return now, later
}

func (o *oneTx) send(batch []*question) {
	if len(batch) == 0 {
		return
	}
	if o.failed() != nil {
		for _, q := range batch {
			q.rows, q.err = refused{err: o.broken}, o.broken
			close(q.turn)
		}
		return
	}
	b := &pgx.Batch{}
	for _, q := range batch {
		b.Queue(q.sql, q.args...)
	}
	setOut(&journey{questions: batch, results: o.tx.SendBatch(o.ctx, b), one: o})
}
