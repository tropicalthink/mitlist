package services

import (
	"context"
	"fmt"
	"sync"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// changeItemAhead makes one change to a list's items in one round trip with
// everything that has to be checked for it (repositories.ItemChange). item is
// checked as far as it can be without the database: check says whether the
// ordinary way would take it. trip.ErrWaits means that nothing was saved and
// the ordinary way is to be gone, which says what is wrong if anything is.
func (s *ListService) changeItemAhead(ctx context.Context, user *models.User, c *repositories.ItemChange, check error) (*models.List, error) {
	sayable := check == nil && c.Sayable()
	if seat, ok := ctx.Value(itemBatchKey{}).(itemBatchSeat); ok {
		if !sayable {
			return nil, errBatchBroke
		}
		return seat.batch.join(ctx, s, user, seat.place, c)
	}
	if !sayable || !trip.Travels(ctx) {
		return nil, trip.ErrWaits
	}
	lists, err := s.listRepo.ChangeItemsAhead(ctx, user.ID, []*repositories.ItemChange{c})
	if err != nil {
		return nil, err
	}
	list := lists[c.ListID]
	return &list, nil
}

// errBatchBroke is what a change of ItemsAhead is told when the batch is not
// saved: it is not to be made at all then. Nobody else hears it, and it is no
// fault to report.
var errBatchBroke = fmt.Errorf("the batch is made another way: %w", api.ErrPermissionDenied)

type itemBatchKey struct{}

// itemBatch is several changes, each made by its own request handler, that
// are saved as one: every handler waits until the last has said what it
// changes.
type itemBatch struct {
	first   []trip.Statement
	mu      sync.Mutex
	missing int
	changes []*repositories.ItemChange
	saved   chan struct{}
	lists   map[uuid.UUID]models.List
	err     error
}

// itemBatchSeat is one change's place in its batch.
type itemBatchSeat struct {
	batch *itemBatch
	place int
}

// SeatedIn is values with ctx's place in ItemsAhead: for a context prepared
// before its change was started, as trip.In.
func SeatedIn(ctx, values context.Context) context.Context {
	if seat := ctx.Value(itemBatchKey{}); seat != nil {
		return context.WithValue(values, itemBatchKey{}, seat)
	}
	return values
}

// ItemsAhead runs changes, each a handler's work that changes one item of a
// list, and saves what they change in one round trip and one transaction,
// after first. An error means that nothing was saved and nobody told, and
// what the handlers answered counts for nothing (trip.ErrWaits), or that it is
// open whether it was saved. Every one of them is to hold its news.
func ItemsAhead(ctx context.Context, first []trip.Statement, changes ...func(context.Context) error) error {
	if !trip.Travels(ctx) {
		return trip.ErrWaits
	}
	b := &itemBatch{first: first, missing: len(changes), changes: make([]*repositories.ItemChange, len(changes)), saved: make(chan struct{})}
	runs := make([]func(context.Context) error, len(changes))
	for i, change := range changes {
		runs[i] = func(ctx context.Context) error {
			defer b.gone(i)
			return change(context.WithValue(ctx, itemBatchKey{}, itemBatchSeat{b, i}))
		}
	}
	err := trip.Together(ctx, runs...)
	if b.err != nil {
		return b.err
	}
	return err
}

// join puts c in its place and returns once all are saved, or are not.
func (b *itemBatch) join(ctx context.Context, s *ListService, user *models.User, place int, c *repositories.ItemChange) (*models.List, error) {
	b.mu.Lock()
	if b.err != nil || b.changes[place] != nil {
		b.endLocked(trip.ErrWaits)
		b.mu.Unlock()
		return nil, errBatchBroke
	}
	b.changes[place] = c
	b.missing--
	last := b.missing == 0
	b.mu.Unlock()
	if last {
		lists, err := s.listRepo.ChangeItemsAhead(ctx, user.ID, b.changes, b.first...)
		b.mu.Lock()
		b.lists = lists
		b.endLocked(err)
		b.mu.Unlock()
	} else {
		trip.Pause(ctx, func() { <-b.saved })
	}
	if b.err != nil {
		return nil, errBatchBroke
	}
	list := b.lists[c.ListID]
	return &list, nil
}

// gone notes that a handler has ended; one that did not join ends the batch.
func (b *itemBatch) gone(place int) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.changes[place] == nil {
		b.endLocked(trip.ErrWaits)
	}
}

func (b *itemBatch) endLocked(err error) {
	select {
	case <-b.saved:
	default:
		b.err = err
		close(b.saved)
	}
}
