package services

import (
	"context"
	"fmt"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ShoppingPresenceService tells a household who is on a shopping trip right
// now ("Sam is shopping now"). It keeps nothing: the SSE hub holds the trip
// in memory until it ends or goes stale (sse.ShoppingStaleAfter).
type ShoppingPresenceService struct {
	listRepo  repositories.ListRepo
	groupRepo repositories.GroupRepo
	hub       *sse.Hub
}

// NewShoppingPresenceService creates the service. A nil hub makes it a no-op.
func NewShoppingPresenceService(listRepo repositories.ListRepo, groupRepo repositories.GroupRepo, hub *sse.Hub) *ShoppingPresenceService {
	return &ShoppingPresenceService{listRepo: listRepo, groupRepo: groupRepo, hub: hub}
}

// maxShoppingLists bounds one trip's lists; a household's trip covers its
// shopping lists, never hundreds.
const maxShoppingLists = 50

// Shop records that user is shopping listIDs in groupID. Only the household's
// own lists count: an id of another household's list, or one the server has
// not seen yet (a list made offline), is left out. With none left the trip
// ends.
func (s *ShoppingPresenceService) Shop(ctx context.Context, user *models.User, groupID uuid.UUID, listIDs []uuid.UUID) error {
	if len(listIDs) > maxShoppingLists {
		listIDs = listIDs[:maxShoppingLists]
	}
	var ids []string
	err := trip.Together(ctx, func(ctx context.Context) error {
		return s.check(ctx, user, groupID)
	}, func(ctx context.Context) error {
		if s.hub == nil || len(listIDs) == 0 {
			return nil
		}
		lists, err := s.listRepo.GetListsByIDs(ctx, listIDs)
		if err != nil {
			return fmt.Errorf("failed to get lists: %w", err)
		}
		for _, l := range lists {
			if l.GroupID == groupID && l.ArchivedAt == nil {
				ids = append(ids, l.ID.String())
			}
		}
		return nil
	})
	if err != nil || s.hub == nil {
		return err
	}
	// The hub tells the household at once.
	if err := trip.Permitted(ctx); err != nil {
		return err
	}
	s.hub.SetShopping(groupID.String(), user.ID.String(), ids)
	return nil
}

// Done ends user's trip in groupID.
func (s *ShoppingPresenceService) Done(ctx context.Context, user *models.User, groupID uuid.UUID) error {
	if err := s.check(ctx, user, groupID); err != nil {
		return err
	}
	if s.hub == nil {
		return nil
	}
	if err := trip.Permitted(ctx); err != nil {
		return err
	}
	s.hub.EndShopping(groupID.String(), user.ID.String())
	return nil
}

func (s *ShoppingPresenceService) check(ctx context.Context, user *models.User, groupID uuid.UUID) error {
	if user == nil {
		return api.ErrUnauthorized
	}
	if !user.IsActive || !user.IsVerified {
		return &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	return requireGroupMember(ctx, s.groupRepo, groupID, user.ID)
}
