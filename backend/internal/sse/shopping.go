package sse

import (
	"encoding/json"
	"slices"
	"sync"
	"time"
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

type shopper struct {
	listIDs []string
	until   time.Time
}

// shoppingBoard keeps, in memory only, who is on a shopping trip in each
// household. Nothing is written anywhere: an entry goes when the trip ends or
// goes stale, and a restart forgets them all (the apps say so again within
// five minutes).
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

// SetShopping records that userID is shopping listIDs in groupID, for
// ShoppingStaleAfter from now, and tells the household. No lists ends the
// trip instead.
func (h *Hub) SetShopping(groupID, userID string, listIDs []string) {
	if len(listIDs) == 0 {
		h.EndShopping(groupID, userID)
		return
	}
	ids := slices.Clone(listIDs)
	slices.Sort(ids)
	ids = slices.Compact(ids)
	b := h.shopping
	b.mu.Lock()
	now := b.now()
	b.pruneLocked(now)
	if b.byGroup[groupID] == nil {
		b.byGroup[groupID] = make(map[string]shopper)
	}
	b.byGroup[groupID][userID] = shopper{listIDs: ids, until: now.Add(ShoppingStaleAfter)}
	b.mu.Unlock()
	// Every word is told, not only a change: it carries the new deadline,
	// which is what keeps the line up on the other phones.
	h.publishShopping(groupID)
}

// EndShopping forgets userID's trip in groupID and tells the household when
// there was one.
func (h *Hub) EndShopping(groupID, userID string) {
	b := h.shopping
	b.mu.Lock()
	_, had := b.byGroup[groupID][userID]
	if had {
		delete(b.byGroup[groupID], userID)
		if len(b.byGroup[groupID]) == 0 {
			delete(b.byGroup, groupID)
		}
	}
	b.mu.Unlock()
	if had {
		h.publishShopping(groupID)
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
