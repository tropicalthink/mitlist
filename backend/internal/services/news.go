package services

import (
	"context"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// news is what people's changes still have to tell their housemates, one
// line per person.
var news safego.Lanes

// tellAfter writes someone's change into their housemates' inboxes and
// digests after the change is answered: they need not wait for it. What one
// person did is told in the order they did it, and a server that stops tells
// it first (safego.Wait). Only one that dies in that moment leaves a
// housemate without the notification; the change itself is saved, and the
// feed and the live events have it.
func tellAfter(ctx context.Context, actorID uuid.UUID, tell func(context.Context)) {
	if held, _ := ctx.Value(heldNewsKey{}).(*heldNews); held != nil {
		held.mu.Lock()
		held.tells = append(held.tells, func() { tellAfter(context.WithValue(ctx, heldNewsKey{}, nil), actorID, tell) })
		held.mu.Unlock()
		return
	}
	// The digests and inboxes it writes are nobody's typing: no commit of
	// them waits for the disk.
	ctx = trip.Unhurried(trip.Alone(ctx))
	news.Go("tell the household", actorID.String(), func() {
		ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
		defer cancel()
		tell(ctx)
	})
}

// piles are the names still to be told of, by whose and what about.
var (
	pilesMu sync.Mutex
	piles   = map[string][]string{}
)

// tellOfName is tellAfter for one of many like it, a line of a visit to a
// list: those that come while an earlier one waits to be told go with it.
func tellOfName(ctx context.Context, actorID, about uuid.UUID, name string, tell func(ctx context.Context, names []string)) {
	if held, _ := ctx.Value(heldNewsKey{}).(*heldNews); held != nil {
		held.mu.Lock()
		held.tells = append(held.tells, func() {
			tellOfName(context.WithValue(ctx, heldNewsKey{}, nil), actorID, about, name, tell)
		})
		held.mu.Unlock()
		return
	}
	key := actorID.String() + about.String()
	pilesMu.Lock()
	piles[key] = append(piles[key], name)
	first := len(piles[key]) == 1
	pilesMu.Unlock()
	if !first {
		return
	}
	tellAfter(ctx, actorID, func(ctx context.Context) {
		pilesMu.Lock()
		names := piles[key]
		delete(piles, key)
		pilesMu.Unlock()
		tell(ctx, names)
	})
}

// told waits until what actorID did so far has been told by this server.
func told(ctx context.Context, actorID uuid.UUID) { news.Done(ctx, actorID.String()) }

// theirs is the account of the person asking, waiting for their session's
// check where user is only who they say they are (api.ReaderFromContext).
func theirs(ctx context.Context, user *models.User) *models.User {
	if known, ok := api.UserFromContext(ctx); ok && known.ID == user.ID {
		return known
	}
	return user
}

type heldNewsKey struct{}

// heldNews is what one of several changes that are saved together has to
// tell.
type heldNews struct {
	mu    sync.Mutex
	tells []func()
}

// HoldNews keeps what the change made with the returned context has to tell,
// live events and notifications, until tell is called: once it is saved. A
// change that is not saved is not told of. The events go where ctx's own do.
func HoldNews(ctx context.Context) (_ context.Context, tell func()) {
	of, _ := ctx.Value(deferredEventsKey{}).(*deferredEvents)
	events, held := &deferredEvents{}, &heldNews{}
	inner := context.WithValue(context.WithValue(ctx, deferredEventsKey{}, events), heldNewsKey{}, held)
	return inner, func() {
		for _, event := range events.events {
			if !of.hold(events.hub, event) {
				events.hub.Publish(event.GroupID, event)
			}
		}
		for _, tell := range held.tells {
			tell()
		}
	}
}
