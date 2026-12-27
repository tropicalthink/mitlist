package services

import (
	"context"
	"encoding/json"
	"sync"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// publishDomainEvent is the common service-side event boundary. Domain events
// intentionally carry identifiers only: consumers can fetch the current
// representation using their existing authorization, and private fields are
// never copied into a long-lived event stream.
// publishListItemsCharged tells the household that an expense now covers items
// of lists, or no longer does: one item change per list, naming no item, on
// which an open app reads the list's items again.
func publishListItemsCharged(ctx context.Context, hub *sse.Hub, groupID uuid.UUID, lists ...uuid.UUID) {
	for _, id := range lists {
		publishDomainEventFrom(ctx, hub, "list:item_updated", groupID, map[string]string{"list_id": id.String()})
	}
}

// publishListItemEvent is the "list:item_*" event every list item write
// publishes, for the services that write list items without ListService.
func publishListItemEvent(hub *sse.Hub, eventType string, groupID, listID, itemID uuid.UUID) {
	publishDomainEvent(hub, eventType, groupID, map[string]string{
		"list_id": listID.String(), "item_id": itemID.String(),
	})
}

func publishDomainEvent(hub *sse.Hub, eventType string, groupID uuid.UUID, payload map[string]string) {
	if event, ok := domainEvent(hub, eventType, groupID, payload); ok {
		hub.Publish(event.GroupID, event)
	}
}

// accessEnds is the event that ends someone's streams and tells the
// household: save goes with the change that ends their access, tell after it
// (sse.Hub.Along).
func accessEnds(hub *sse.Hub, eventType string, groupID uuid.UUID, payload map[string]string) (save []trip.Statement, tell func()) {
	event, ok := domainEvent(hub, eventType, groupID, payload)
	if !ok {
		return nil, func() {}
	}
	return hub.Along(event)
}

func domainEvent(hub *sse.Hub, eventType string, groupID uuid.UUID, payload map[string]string) (sse.Event, bool) {
	if hub == nil || groupID == uuid.Nil {
		return sse.Event{}, false
	}
	data, err := json.Marshal(payload)
	if err != nil {
		return sse.Event{}, false
	}
	return sse.Event{Type: eventType, GroupID: groupID.String(), Payload: data}, true
}

// PublishMembersLeft tells each household that a member left it, as leaving
// does, so open apps drop them from the roster and the calendar: for account
// deletion and guest retirement, which end memberships without the person
// leaving through the household.
func PublishMembersLeft(hub *sse.Hub, left []repositories.EndedMembership) {
	for _, m := range left {
		publishMemberGone(hub, "member:left", m.GroupID, map[string]string{"user_id": m.UserID.String()})
	}
}

// publishMemberGone tells a household that someone no longer lives there, and
// what went with them, as open screens read their own part again only for an
// event about it: the calendars they shared, the turns housemates now have,
// the dinners nobody cooks yet.
func publishMemberGone(hub *sse.Hub, eventType string, groupID uuid.UUID, payload map[string]string) {
	publishDomainEvent(hub, eventType, groupID, payload)
	publishWentWith(hub, groupID, payload["user_id"])
}

// publishWentWith is publishMemberGone's news of what went with userID.
func publishWentWith(hub *sse.Hub, groupID uuid.UUID, userID string) {
	publishDomainEvent(hub, EventCalendarExternalChanged, groupID, map[string]string{"user_id": userID})
	publishDomainEvent(hub, "chore:updated", groupID, map[string]string{"group_id": groupID.String()})
	publishDomainEvent(hub, "meal_plan:updated", groupID, map[string]string{"group_id": groupID.String()})
}

// publishMemberHere tells a household that someone moved in, or is back: a
// cleaning plan everyone is in has a place for them from its next week on.
func publishMemberHere(hub *sse.Hub, groupID uuid.UUID, payload map[string]string) {
	publishDomainEvent(hub, "member:joined", groupID, payload)
	publishDomainEvent(hub, "chore:updated", groupID, map[string]string{"group_id": groupID.String()})
}

// publishStay tells a household that a member's last day or time away changed.
// Whose turn comes next depends on it, so chores are read again too.
func publishStay(hub *sse.Hub, groupID, userID uuid.UUID) {
	publishDomainEvent(hub, "member:stay_changed", groupID, map[string]string{"user_id": userID.String()})
	publishDomainEvent(hub, "chore:updated", groupID, map[string]string{"group_id": groupID.String()})
}

type writerKey struct{}

// WithWriter marks ctx as a write the app install clientID (its
// X-Mitlist-Client-Id) has already applied on its own device. The list events
// the write publishes carry the id as "client_id", so that app skips the echo
// instead of refetching the list; every other device, the same person's
// included, refetches as before.
func WithWriter(ctx context.Context, clientID string) context.Context {
	return context.WithValue(ctx, writerKey{}, clientID)
}

// publishDomainEventFrom is publishDomainEvent for a write made in ctx: the
// event names the app that made it (see WithWriter).
func publishDomainEventFrom(ctx context.Context, hub *sse.Hub, eventType string, groupID uuid.UUID, payload map[string]string) {
	if clientID, _ := ctx.Value(writerKey{}).(string); clientID != "" {
		payload["client_id"] = clientID
	}
	event, ok := domainEvent(hub, eventType, groupID, payload)
	// A change that found nothing to write has not been let through by a write
	// yet: it may be a repeat, or from someone signed out.
	if !ok || trip.Permitted(ctx) != nil {
		return
	}
	if held, _ := ctx.Value(deferredEventsKey{}).(*deferredEvents); held.hold(hub, event) {
		return
	}
	hub.Publish(event.GroupID, event)
}

type deferredEventsKey struct{}

// deferredEvents are the events of one batch of writes, held for one publish.
type deferredEvents struct {
	mu     sync.Mutex
	hub    *sse.Hub
	events []sse.Event
}

// WithDeferredEvents holds the domain events the writes in ctx publish until
// the returned flush publishes them, in order and in one write: a batch of
// list writes then commits its events once instead of once each, and
// housemates' apps hear of the batch when it ends.
func WithDeferredEvents(ctx context.Context) (context.Context, func()) {
	held := &deferredEvents{}
	return context.WithValue(ctx, deferredEventsKey{}, held), held.flush
}

// hold keeps event for the flush; false when there is no batch (or the event
// is for another hub), so the caller publishes it now.
func (d *deferredEvents) hold(hub *sse.Hub, event sse.Event) bool {
	if d == nil {
		return false
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.hub != nil && d.hub != hub {
		return false
	}
	d.hub = hub
	d.events = append(d.events, event)
	return true
}

func (d *deferredEvents) flush() {
	d.mu.Lock()
	hub, events := d.hub, d.events
	d.events = nil
	d.mu.Unlock()
	if len(events) > 0 {
		hub.PublishMany(events)
	}
}
