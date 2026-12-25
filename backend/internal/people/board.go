package people

import (
	"context"
	"errors"
	"slices"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
)

// card is one person as the list needs them: no address, no reasons.
type card struct {
	*Signals
	rules Verdict
}

// board holds everybody, judged, for as long as counting them takes. It is
// kept in memory only and made when somebody looks: a verdict is never
// written down, so it cannot go stale in a table or be mistaken for a fact.
type board struct {
	at    time.Time
	took  time.Duration
	cards []card
}

// fresh for half a minute, and longer the longer counting takes, so a large
// server is not kept busy by somebody clicking through filters.
func (b *board) fresh(now time.Time) bool {
	keep := min(max(30*time.Second, 30*b.took), 10*time.Minute)
	return now.Sub(b.at) < keep
}

var errCounting = errors.New("still counting")

type boards struct {
	db  repositories.DBTX
	own string
	now func() time.Time

	mu      sync.Mutex
	current *board
	making  chan struct{}
	failed  error
}

// boardPatience is how long somebody waits for a count before they are told
// that it is still going.
const boardPatience = 8 * time.Second

// get returns the current board, making a new one when it is old. While one
// is made the old one is shown; without any, the asker waits a little.
func (b *boards) get(ctx context.Context) (*board, error) {
	b.mu.Lock()
	if b.current != nil && b.current.fresh(b.now()) {
		defer b.mu.Unlock()
		return b.current, nil
	}
	if b.making == nil {
		done := make(chan struct{})
		b.making = done
		safego.Go("count people", func() { b.make(done) })
	}
	making := b.making
	b.mu.Unlock()

	patience := time.NewTimer(boardPatience)
	defer patience.Stop()
	select {
	case <-making:
	case <-patience.C:
	case <-ctx.Done():
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	switch {
	case b.current != nil:
		return b.current, nil
	case b.failed != nil:
		return nil, b.failed
	default:
		return nil, errCounting
	}
}

func (b *boards) make(done chan struct{}) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	var made *board
	err := errors.New("counting people stopped")
	defer func() {
		b.mu.Lock()
		defer b.mu.Unlock()
		if err != nil {
			log.Error().Err(err).Msg("counting people failed")
		} else {
			b.current = made
		}
		b.failed, b.making = err, nil
		close(done)
	}()
	made, err = makeBoard(ctx, b.db, b.own, b.now())
}

func makeBoard(ctx context.Context, db repositories.DBTX, own string, asOf time.Time) (*board, error) {
	start := time.Now()
	all, err := (&reader{db: db, asOf: asOf, own: own}).read(ctx)
	if err != nil {
		return nil, err
	}
	b := &board{at: asOf, cards: make([]card, len(all))}
	for i, s := range all {
		v := judge(s, asOf)
		s.SeenOn = nil // only the daily numbers need the days
		b.cards[i] = card{s, Verdict{Is: v.Is, Sure: v.Sure}}
	}
	slices.SortFunc(b.cards, func(x, y card) int {
		if c := y.Created.Compare(x.Created); c != 0 {
			return c
		}
		return slices.Compare(x.ID[:], y.ID[:])
	})
	b.took = time.Since(start)
	return b, nil
}

// labels are read each time: one set on the other server counts at once.
func (b *boards) labels(ctx context.Context) (map[uuid.UUID]Is, error) {
	rows, err := b.db.Query(ctx, `SELECT user_id, label FROM people_labels`)
	if err != nil {
		return nil, err
	}
	out := map[uuid.UUID]Is{}
	var id uuid.UUID
	var is Is
	_, err = pgx.ForEachRow(rows, []any{&id, &is}, func() error {
		out[id] = is
		return nil
	})
	return out, err
}

func (c *card) is(labels map[uuid.UUID]Is) (is Is, sure string, byHand bool) {
	if l, ok := labels[c.ID]; ok {
		return l, Sure, true
	}
	return c.rules.Is, c.rules.Sure, false
}
