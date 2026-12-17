package services

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
)

// ActivityRepo is the interface for activity repository operations.
type ActivityRepo interface {
	ListActivity(ctx context.Context, groupID uuid.UUID, q models.ActivityQuery) ([]models.ActivityEvent, error)
}

// ActivityService aggregates recent household events.
type ActivityService struct {
	repo      ActivityRepo
	groupRepo GroupMembershipChecker
}

// GroupMembershipChecker is a minimal interface for membership checks.
type GroupMembershipChecker interface {
	GetMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error)
}

// NewActivityService creates a new ActivityService.
func NewActivityService(repo ActivityRepo, groupRepo GroupMembershipChecker) *ActivityService {
	return &ActivityService{repo: repo, groupRepo: groupRepo}
}

func (s *ActivityService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

// ActivityRead is one read of the feed: at most Limit lines after Before,
// with the kinds and grouping the reader asked for.
type ActivityRead struct {
	Limit   int
	Before  *models.ActivityCursor
	Include models.ActivityIncludes
}

// ActivityPage is a page of the feed and, when there is more, where the
// next page starts.
type ActivityPage struct {
	Events []models.ActivityEvent
	Next   *models.ActivityCursor
}

// MaxActivityLimit is the most lines (or events) one read returns.
const MaxActivityLimit = 500

// activityGroupGap is how far apart two events of a run may be and still
// read as one line ("Sam added 8 things to Groceries").
const activityGroupGap = 30 * time.Minute

// ListActivity returns a page of the household's feed.
func (s *ActivityService) ListActivity(ctx context.Context, user *models.User, groupID uuid.UUID, read ActivityRead) (ActivityPage, error) {
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return ActivityPage{}, err
	}
	return s.readActivityForMember(ctx, groupID, read)
}

// readActivityForMember is for composite services that have already proved
// membership. Keeping it package-private prevents handlers from bypassing
// the public authorization boundary.
//
// Grouped, it reads up to five times as many events as lines asked for (at
// least 50, at most MaxActivityLimit) and merges runs; a run cut off by the
// end of that read is left for the next page, unless it is the only line.
func (s *ActivityService) readActivityForMember(ctx context.Context, groupID uuid.UUID, read ActivityRead) (ActivityPage, error) {
	limit := read.Limit
	if limit <= 0 {
		limit = 10
	}
	limit = min(limit, MaxActivityLimit)
	raw := limit
	if read.Include.Grouped {
		raw = min(max(limit*5, 50), MaxActivityLimit)
	}
	events, err := s.repo.ListActivity(ctx, groupID, models.ActivityQuery{
		Limit: raw + 1, Before: read.Before, Kinds: read.Include.Kinds,
	})
	if err != nil {
		return ActivityPage{}, err
	}
	more := len(events) > raw
	if more {
		events = events[:raw]
	}
	if !read.Include.Grouped {
		page := ActivityPage{Events: events}
		if page.Events == nil {
			page.Events = []models.ActivityEvent{}
		}
		if more {
			next := models.CursorOf(events[len(events)-1])
			page.Next = &next
		}
		return page, nil
	}

	lines := GroupActivity(events, activityGroupGap)
	if more && len(lines) > 1 && groupableActivity(lines[len(lines)-1].Event.Type) {
		lines = lines[:len(lines)-1]
	}
	if len(lines) > limit {
		lines = lines[:limit]
		more = true
	}
	page := ActivityPage{Events: make([]models.ActivityEvent, 0, len(lines))}
	for _, line := range lines {
		page.Events = append(page.Events, line.Event)
	}
	if more && len(lines) > 0 {
		next := models.CursorOf(lines[len(lines)-1].Oldest)
		page.Next = &next
	}
	return page, nil
}

// ActivityLine is one line of a grouped feed: Event is the run's newest
// event with Count set when it stands for more than one, Oldest the run's
// oldest event (where the next page starts).
type ActivityLine struct {
	Event  models.ActivityEvent
	Oldest models.ActivityEvent
}

// groupableActivity says which kinds come in runs worth merging: a list
// filled or a shop ticked off item by item.
func groupableActivity(t models.ActivityType) bool {
	return t == models.ActivityTypeListItemAdded || t == models.ActivityTypeListItemChecked
}

func sameRun(a, b models.ActivityEvent) bool {
	if a.Type != b.Type || a.EntityType != b.EntityType || a.EntityId != b.EntityId {
		return false
	}
	if (a.UserID == nil) != (b.UserID == nil) {
		return false
	}
	return a.UserID == nil || *a.UserID == *b.UserID
}

// GroupActivity merges runs in a newest-first feed: the same person doing
// the same kind of thing to the same list, one event right after another
// and each within [gap] of the one before, is one line. Other kinds stay
// one line each, in order.
func GroupActivity(events []models.ActivityEvent, gap time.Duration) []ActivityLine {
	lines := make([]ActivityLine, 0, len(events))
	for _, e := range events {
		if n := len(lines); n > 0 {
			last := &lines[n-1]
			if groupableActivity(e.Type) && sameRun(last.Event, e) && last.Oldest.CreatedAt.Sub(e.CreatedAt) <= gap {
				last.Event.Count = max(last.Event.Count, 1) + 1
				last.Oldest = e
				continue
			}
		}
		lines = append(lines, ActivityLine{Event: e, Oldest: e})
	}
	return lines
}
