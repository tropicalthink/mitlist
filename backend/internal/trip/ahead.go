package trip

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// ErrWaits says that a change was not saved ahead: it has to be made the
// ordinary way, which asks first and says what is wrong if anything is.
var ErrWaits = errors.New("trip: the change has to wait for its checks")

// Ahead saves a change in one round trip with the checks it depends on: the
// request's own (the proofs given to WritesAfter), then statements, which
// begin with whatever else has to hold (Check, Some, Exactly) before anything
// is written. Postgres runs them one after another in one transaction, so
// what is refused ends it before the change, and nothing is saved.
//
// It is for a change that can be said in SQL without looking at anything
// first. ErrWaits means that nothing was saved, whatever the reason: a
// refusal, a request that does not travel, or a proof there is none of. The
// caller then takes the ordinary way, the one place that words refusals.
// Any other error leaves open whether it was saved (the connection went).
func (d *DB) Ahead(ctx context.Context, statements ...Statement) error {
	m := travellerOf(ctx)
	p, _ := ctx.Value(permitKey{}).(*permit)
	if m == nil || p == nil || m.party.one != nil || m.reading.Load() != nil {
		return ErrWaits
	}
	proof := p.proof()
	if len(proof) == 0 {
		return ErrWaits
	}
	q := &question{ctx: ctx, pool: d.pool, change: append(proof, statements...), turn: make(chan struct{})}
	if err := m.party.save(q); err != nil {
		return err
	}
	// Saved. The checks as Go words them were read beside it and must agree.
	if err := allowed(ctx); err != nil {
		logger.FromContext(ctx).Error().Err(err).Msg("a change was saved ahead of a check that refuses it")
		return err
	}
	return nil
}

func (p *party) save(q *question) error {
	p.mu.Lock()
	p.queue = append(p.queue, q)
	batch := p.dueLocked()
	p.mu.Unlock()
	p.send(batch)
	<-q.turn
	if q.alone {
		return ErrWaits
	}
	return q.err
}

// save reads the answers to q, a change and the journey's last question, and
// so whether it was saved.
func (t *journey) save(q *question) {
	var err error
	if panicked := safego.Run("read the answers to a change", func() {
		for _, s := range q.change {
			if err = s.read(t.results); err != nil {
				return
			}
		}
	}); panicked != nil {
		err = panicked
	}
	t.end = t.results.Close()
	var said *pgconn.PgError
	t.undone = errors.As(t.end, &said) || pgconn.SafeToRetry(t.end)
	switch {
	case t.undone:
		q.err = ErrWaits
	case t.end != nil:
		q.err = t.end
	default:
		q.err = err // saved, but an answer could not be read
	}
	if t.home != nil {
		t.home()
	}
	close(q.turn)
}
