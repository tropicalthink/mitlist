package sse

import (
	"context"
	"encoding/json"
	"slices"
	"sync"
	"time"

	"github.com/mitlist-app/mitlist/internal/safego"
)

// ShoppingStaleAfter is how long a housemate shows as shopping after the last
// word from their trip. The app speaks when the trip opens, on ticks (at most
// once a minute) and every five minutes while the trip is on screen, so an
// open trip never goes stale. A locked phone stays "shopping" through a queue
// or a deli counter (the gaps between two ticks in a shop rarely pass ten
// minutes), and a trip left open when the app was killed or the shop was
// over disappears a quarter of an hour later instead of lingering for the
// rest of the day.
const ShoppingStaleAfter = 15 * time.Minute

// ShoppingEventType is the transient event that tells a household who is
// shopping which lists right now. An older app ignores it.
const ShoppingEventType = "presence:shopping"

// NodeShoppingType marks a Watch event carrying a trip started, renewed or
// ended on another node; its Payload is a ShoppingTrip. It is never stored or
// sent to a stream.
const NodeShoppingType = "shopping:node"

// ShoppingTrip is one person's trip as the nodes tell each other. No lists
// ends it; StaleIn is what is left of it, so each node's own clock counts it
// down.
type ShoppingTrip struct {
	UserID  string        `json:"user_id"`
	ListIDs []string      `json:"list_ids,omitempty"`
	StaleIn time.Duration `json:"stale_in"`
}

// ShoppingSharer is implemented by stores that tell the other API nodes about
// the trips said to this one. Such a store's Watch also yields the other
// nodes' trips, as NodeShoppingType events.
type ShoppingSharer interface {
	ShareShopping(ctx context.Context, groupID string, trip ShoppingTrip) error
}

type shopper struct {
	listIDs []string
	until   time.Time
}

// shoppingBoard keeps, in memory only, who is on a shopping trip in each
// household. Every node keeps one, and the nodes tell each other each trip
// said to them (ShoppingSharer). Nothing is written anywhere: an entry goes
// when the trip ends or goes stale, and a restart forgets them all (the apps
// say so again within five minutes).
type shoppingBoard struct {
	mu      sync.Mutex
	now     func() time.Time
	byGroup map[string]map[string]shopper
}

func newShoppingBoard() *shoppingBoard {
	return &shoppingBoard{now: time.Now, byGroup: make(map[string]map[string]shopper)}
}

// pruneLocked drops every stale entry in every household. The board holds a
// handful of entries, so a full pass is cheaper than bookkeeping.
func (b *shoppingBoard) pruneLocked(now time.Time) {
	for groupID, shoppers := range b.byGroup {
		for userID, s := range shoppers {
			if !now.Before(s.until) {
				delete(shoppers, userID)
			}
		}
		if len(shoppers) == 0 {
			delete(b.byGroup, groupID)
		}
	}
}

// ShoppingPerson is one housemate on a trip as the event carries it.
type ShoppingPerson struct {
	UserID  string   `json:"user_id"`
	ListIDs []string `json:"list_ids"`
	// StaleIn is the number of seconds until the entry goes stale without a
	// new word from the trip. The app hides the line then by itself.
	StaleIn int `json:"stale_in"`
}

// set records userID's trip on listIDs in groupID, stale after staleIn.
func (b *shoppingBoard) set(groupID, userID string, listIDs []string, staleIn time.Duration) {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := b.now()
	b.pruneLocked(now)
	if b.byGroup[groupID] == nil {
		b.byGroup[groupID] = make(map[string]shopper)
	}
	b.byGroup[groupID][userID] = shopper{listIDs: listIDs, until: now.Add(staleIn)}
}

// end forgets userID's trip in groupID, reporting whether there was one.
func (b *shoppingBoard) end(groupID, userID string) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	if _, had := b.byGroup[groupID][userID]; !had {
		return false
	}
	delete(b.byGroup[groupID], userID)
	if len(b.byGroup[groupID]) == 0 {
		delete(b.byGroup, groupID)
	}
	return true
}

// dropGroup forgets every trip in groupID, answering whose they were.
func (b *shoppingBoard) dropGroup(groupID string) []string {
	b.mu.Lock()
	defer b.mu.Unlock()
	userIDs := make([]string, 0, len(b.byGroup[groupID]))
	for userID := range b.byGroup[groupID] {
		userIDs = append(userIDs, userID)
	}
	delete(b.byGroup, groupID)
	return userIDs
}

// SetShopping records that userID is shopping listIDs in groupID, for
// ShoppingStaleAfter from now, and tells the household and the other nodes.
// No lists ends the trip instead.
func (h *Hub) SetShopping(groupID, userID string, listIDs []string) {
	if len(listIDs) == 0 {
		h.EndShopping(groupID, userID)
		return
	}
	ids := slices.Clone(listIDs)
	slices.Sort(ids)
	ids = slices.Compact(ids)
	h.shopping.set(groupID, userID, ids, ShoppingStaleAfter)
	// Every word is told, not only a change: it carries the new deadline,
	// which is what keeps the line up on the other phones.
	h.publishShopping(groupID)
	h.shareShopping(groupID, ShoppingTrip{UserID: userID, ListIDs: ids, StaleIn: ShoppingStaleAfter})
}

// EndShopping forgets userID's trip in groupID and tells the household when
// there was one here. The other nodes are told either way: the trip may have
// been said to one of them.
func (h *Hub) EndShopping(groupID, userID string) {
	if h.shopping.end(groupID, userID) {
		h.publishShopping(groupID)
	}
	h.shareShopping(groupID, ShoppingTrip{UserID: userID})
}

func (h *Hub) shareShopping(groupID string, trip ShoppingTrip) {
	sharer, ok := h.store.(ShoppingSharer)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = sharer.ShareShopping(ctx, groupID, trip)
}

// shareShoppingEnds tells the other nodes these people's trips are over;
// whoever ended them need not wait for that.
func (h *Hub) shareShoppingEnds(groupID string, userIDs ...string) {
	if _, ok := h.store.(ShoppingSharer); !ok || len(userIDs) == 0 {
		return
	}
	safego.Go("tell the other nodes a trip ended", func() {
		for _, userID := range userIDs {
			h.shareShopping(groupID, ShoppingTrip{UserID: userID})
		}
	})
}

// applyNodeShopping puts a trip another node was told on this node's board
// and shows it to the household's streams here.
func (h *Hub) applyNodeShopping(event Event) {
	var trip ShoppingTrip
	if json.Unmarshal(event.Payload, &trip) != nil || trip.UserID == "" {
		return
	}
	if len(trip.ListIDs) == 0 {
		if !h.shopping.end(event.GroupID, trip.UserID) {
			return
		}
	} else {
		h.shopping.set(event.GroupID, trip.UserID, trip.ListIDs, trip.StaleIn)
	}
	if ev, err := h.ShoppingEvent(event.GroupID); err == nil {
		h.deliver(ev)
	}
}

// Shoppers returns who is shopping in groupID now, ordered by user id.
func (h *Hub) Shoppers(groupID string) []ShoppingPerson {
	b := h.shopping
	b.mu.Lock()
	defer b.mu.Unlock()
	now := b.now()
	b.pruneLocked(now)
	out := make([]ShoppingPerson, 0, len(b.byGroup[groupID]))
	for userID, s := range b.byGroup[groupID] {
		staleIn := int(s.until.Sub(now).Round(time.Second) / time.Second)
		out = append(out, ShoppingPerson{UserID: userID, ListIDs: slices.Clone(s.listIDs), StaleIn: staleIn})
	}
	slices.SortFunc(out, func(a, b ShoppingPerson) int {
		switch {
		case a.UserID < b.UserID:
			return -1
		case a.UserID > b.UserID:
			return 1
		}
		return 0
	})
	return out
}

// ShoppingEvent builds the household's current "presence:shopping" event:
// {"shoppers":[{"user_id","list_ids","stale_in"}]}.
func (h *Hub) ShoppingEvent(groupID string) (Event, error) {
	payload, err := json.Marshal(map[string][]ShoppingPerson{"shoppers": h.Shoppers(groupID)})
	if err != nil {
		return Event{}, err
	}
	return Event{Type: ShoppingEventType, GroupID: groupID, Payload: payload, Transient: true}, nil
}

func (h *Hub) publishShopping(groupID string) {
	ev, err := h.ShoppingEvent(groupID)
	if err != nil {
		return
	}
	h.Publish(groupID, ev)
}
