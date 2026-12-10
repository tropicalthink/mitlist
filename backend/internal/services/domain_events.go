package services

import (
	"context"
	"encoding/json"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// publishDomainEvent is the common service-side event boundary. Domain events
// intentionally carry identifiers only: consumers can fetch the current
// representation using their existing authorization, and private fields are
// never copied into a long-lived event stream.
// publishListItemEvent is the "list:item_*" event every list item write
// publishes, for the services that write list items without ListService.
func publishListItemEvent(hub *sse.Hub, eventType string, groupID, listID, itemID uuid.UUID) {
	publishDomainEvent(hub, eventType, groupID, map[string]string{
		"list_id": listID.String(), "item_id": itemID.String(),
	})
}

func publishDomainEvent(hub *sse.Hub, eventType string, groupID uuid.UUID, payload map[string]string) {
	if hub == nil || groupID == uuid.Nil {
		return
	}
	data, err := json.Marshal(payload)
	if err != nil {
		return
	}
	hub.Publish(groupID.String(), sse.Event{
		Type:    eventType,
		GroupID: groupID.String(),
		Payload: data,
	})
}

// PublishMembersLeft tells each household that a member left it, as leaving
// does, so open apps drop them from the roster and the calendar: for account
// deletion and guest retirement, which end memberships without the person
// leaving through the household.
func PublishMembersLeft(hub *sse.Hub, left []repositories.EndedMembership) {
	for _, m := range left {
		payload := map[string]string{"user_id": m.UserID.String()}
		publishDomainEvent(hub, "member:left", m.GroupID, payload)
		// Their calendar shares with the household ended with the membership.
		publishDomainEvent(hub, EventCalendarExternalChanged, m.GroupID, payload)
	}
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
	publishDomainEvent(hub, eventType, groupID, payload)
}
