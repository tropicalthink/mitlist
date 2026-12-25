package services

import (
	"context"
	"encoding/json"
	"slices"
	"strings"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ListContents is what a "list:*" event is about as it is while it is sent
// (sse.Event.Contents, contracts/live): an open app writes it down
// instead of reading the list again. An event without any is one the app has
// to ask about.
//
// It is read when the event is sent, not when the change was made: a stream
// that sends two states of a line sends the later one last, whichever way the
// changes and their events crossed.
type ListContents struct {
	Items []models.ListItem `json:"items,omitempty"`
	Gone  []models.GoneItem `json:"gone,omitempty"`
	Lists []models.List     `json:"lists,omitempty"`
}

// maxEventItems is how many lines one event names at most: past that, an app
// reads the list at once.
const maxEventItems = 200

// itemsKey names the lines an event about several is about.
const itemsKey = "item_ids"

// namingItems adds the lines ids to an event's payload, when they are few
// enough.
func namingItems(payload map[string]string, ids []uuid.UUID) map[string]string {
	if len(ids) == 0 || len(ids) > maxEventItems {
		return payload
	}
	names := make([]string, len(ids))
	for i, id := range ids {
		names[i] = id.String()
	}
	payload[itemsKey] = strings.Join(names, ",")
	return payload
}

type listsNow interface {
	ItemsNow(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]models.ListItem, map[uuid.UUID]models.GoneItem, error)
	ListsNow(ctx context.Context, ids []uuid.UUID, perList int) (map[uuid.UUID]models.List, error)
}

// DescribeLists puts what events are about into them (sse.Describer), read
// at once for all of them. What several are about is in the last of them.
func DescribeLists(repo listsNow) sse.Describer {
	return func(ctx context.Context, events []*sse.Event) error {
		lastItem, lastList := map[uuid.UUID]int{}, map[uuid.UUID]int{}
		described := make([]*ListContents, len(events))
		for i, e := range events {
			items, list := listEventIsAbout(e)
			if len(items) == 0 && list == uuid.Nil && e.Type != "list:deleted" {
				continue
			}
			described[i] = &ListContents{}
			for _, id := range items {
				lastItem[id] = i
			}
			if list != uuid.Nil {
				lastList[list] = i
			}
		}
		var live map[uuid.UUID]models.ListItem
		var gone map[uuid.UUID]models.GoneItem
		var lists map[uuid.UUID]models.List
		err := trip.Together(ctx, func(ctx context.Context) (err error) {
			if len(lastItem) > 0 {
				live, gone, err = repo.ItemsNow(ctx, keysOf(lastItem))
			}
			return err
		}, func(ctx context.Context) (err error) {
			if len(lastList) > 0 {
				lists, err = repo.ListsNow(ctx, keysOf(lastList), listHubPreviewLines)
			}
			return err
		})
		if err != nil {
			return err
		}
		for id, i := range lastItem {
			if item, ok := live[id]; ok {
				described[i].Items = append(described[i].Items, item)
			} else if item, ok := gone[id]; ok {
				described[i].Gone = append(described[i].Gone, item)
			} else {
				described[i].Gone = append(described[i].Gone, models.GoneItem{ID: id})
			}
		}
		for id, i := range lastList {
			if list, ok := lists[id]; ok {
				described[i].Lists = append(described[i].Lists, list)
			}
		}
		for i, contents := range described {
			if contents != nil {
				slices.SortFunc(contents.Items, func(a, b models.ListItem) int { return a.Position - b.Position })
				events[i].Contents = contents
			}
		}
		return nil
	}
}

func keysOf(m map[uuid.UUID]int) []uuid.UUID {
	ids := make([]uuid.UUID, 0, len(m))
	for id := range m {
		ids = append(ids, id)
	}
	return ids
}

// listEventIsAbout answers the lines, or the list, a "list:*" event names.
func listEventIsAbout(e *sse.Event) (items []uuid.UUID, list uuid.UUID) {
	if !strings.HasPrefix(e.Type, "list:") {
		return nil, uuid.Nil
	}
	var about struct {
		ListID  string `json:"list_id"`
		ItemID  string `json:"item_id"`
		ItemIDs string `json:"item_ids"`
	}
	if json.Unmarshal(e.Payload, &about) != nil {
		return nil, uuid.Nil
	}
	switch e.Type {
	case "list:created", "list:updated", "list:archived":
		list, _ = uuid.Parse(about.ListID)
		return nil, list
	case "list:deleted":
		// It says it all.
		return nil, uuid.Nil
	}
	for name := range strings.SplitSeq(about.ItemIDs+","+about.ItemID, ",") {
		if id, err := uuid.Parse(name); err == nil {
			items = append(items, id)
		}
	}
	return items, uuid.Nil
}
