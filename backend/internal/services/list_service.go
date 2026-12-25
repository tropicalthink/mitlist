package services

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

// listPushPayload is the FCM/VAPID push message structure for list events.
type listPushPayload struct {
	Title string                     `json:"title"`
	Body  string                     `json:"body"`
	Data  models.NotificationPayload `json:"data"`
}

// ListService provides business logic for lists and list items.
type ListService struct {
	listRepo   repositories.ListRepo
	groupRepo  repositories.GroupRepo
	hub        *sse.Hub               // optional; nil disables SSE broadcasts
	pushSvc    PushService            // optional; nil disables push broadcasts
	dispatcher NotificationDispatcher // optional; nil disables persist+push dispatch
	// attachments is optional; nil leaves a deleted list's item photos stored.
	attachments attachmentDeleter
	// expenses records the expense "Generate expense" makes (FinanceService).
	expenses expenseCreator
}

// expenseCreator makes the expense of a list (FinanceService).
type expenseCreator interface {
	EqualExpense(payer uuid.UUID, amount int64, group *models.Group, members []models.GroupMembership) (*models.Expense, []models.Split, error)
	ExpenseCreated(ctx context.Context, userID uuid.UUID, expense *models.Expense)
	GetExpense(ctx context.Context, userID, expenseID uuid.UUID) (*models.Expense, error)
}

// generatedExpenseGuard charges each priced list item in one expense
// (repositories.ListRepository.GenerateExpenseOnce).
type generatedExpenseGuard interface {
	GenerateExpenseOnce(ctx context.Context, listID uuid.UUID, decide func(repositories.ListCharge) (*models.Expense, []models.Split, error)) error
}

// SetExpenses injects the finance service that records a list's expense.
func (s *ListService) SetExpenses(e expenseCreator) { s.expenses = e }

// NewListService creates a new ListService.
func NewListService(listRepo repositories.ListRepo, groupRepo repositories.GroupRepo) *ListService {
	return &ListService{
		listRepo:  listRepo,
		groupRepo: groupRepo,
	}
}

// SetHub injects the SSE hub for real-time event broadcasts.
func (s *ListService) SetHub(h *sse.Hub) { s.hub = h }

// SetPush injects the push service for mobile/web push broadcasts.
func (s *ListService) SetPush(p PushService) { s.pushSvc = p }

// SetDispatcher injects the notification dispatcher for persist+push broadcasts.
func (s *ListService) SetDispatcher(d NotificationDispatcher) { s.dispatcher = d }

// SetAttachments injects the attachment service that deletes the item photos
// a deleted list leaves behind.
func (s *ListService) SetAttachments(a attachmentDeleter) { s.attachments = a }

// broadcastListPush persists in-app feed rows and sends push to all group members
// except the actor. Uses the dispatcher when available (persist+push); falls back
// to push-only when only pushSvc is set.
func (s *ListService) broadcastListPush(ctx context.Context, list *models.List, actorID uuid.UUID, actorName string, itemNames []string) {
	title := list.Name + " updated"
	saying := func(itemName string) string { return actorName + " added " + itemName + " to " + list.Name }
	if s.dispatcher != nil {
		itemName := itemNames[len(itemNames)-1]
		notifPayload := models.NotificationPayload{
			Screen:     models.ScreenListDetail,
			EntityType: models.EntityTypeList,
			ID:         list.ID.String(),
			GroupID:    list.GroupID.String(),
			ActorName:  actorName,
			EntityName: list.Name,
			ItemName:   itemName,
			ItemNames:  itemNames,
		}
		_ = s.dispatcher.DispatchToGroup(ctx, list.GroupID, actorID, models.NotificationTypeListItemAdded, title, saying(itemName), notifPayload)
		return
	}
	if s.pushSvc == nil {
		return
	}
	for _, itemName := range itemNames {
		payload := listPushPayload{
			Title: title,
			Body:  saying(itemName),
			Data: models.NotificationPayload{
				Screen:     models.ScreenListDetail,
				EntityType: models.EntityTypeList,
				ID:         list.ID.String(),
				GroupID:    list.GroupID.String(),
				ActorName:  actorName,
				EntityName: list.Name,
				ItemName:   itemName,
			},
		}
		data, _ := json.Marshal(payload)
		_ = s.pushSvc.BroadcastToGroupExcluding(list.GroupID, actorID, string(data))
	}
}

// queueListItemNotification enqueues an item-added digest entry for the add
// paths that bypass CreateItem (amount merges and batch adds), so the
// end-of-session summary counts every item the person added. Digest-only by
// design: the legacy push-only fallback would send one raw push per item,
// which is exactly the spam the digest exists to prevent.
func (s *ListService) queueListItemNotification(ctx context.Context, list *models.List, user *models.User, itemName string) {
	if s.dispatcher == nil {
		return
	}
	s.tellOfItem(ctx, list, user, itemName)
}

// tellOfItem tells the household that user added an item.
func (s *ListService) tellOfItem(ctx context.Context, list *models.List, user *models.User, itemName string) {
	if s.dispatcher == nil && s.pushSvc == nil {
		return
	}
	tellOfName(ctx, user.ID, list.ID, itemName, func(ctx context.Context, names []string) {
		s.broadcastListPush(ctx, list, user.ID, displayName(theirs(ctx, user)), names)
	})
}

// publishItem emits an SSE event for a list item mutation made in ctx.
func (s *ListService) publishItem(ctx context.Context, eventType string, groupID uuid.UUID, item *models.ListItem) {
	payload := map[string]string{
		"list_id": item.ListID.String(), "item_id": item.ID.String(),
	}
	// Who ticked it, so open lists draw the tick in their ink (plan 072).
	if item.Checked && item.CheckedBy != nil {
		payload["checked_by"] = item.CheckedBy.String()
	}
	// The receipt that ticked it (plans/072 thread 3).
	if item.Checked && item.TickedByExpenseID != nil {
		payload["ticked_by_expense_id"] = item.TickedByExpenseID.String()
	}
	publishDomainEventFrom(ctx, s.hub, eventType, groupID, payload)
}

// publishListEvent emits an SSE event for a list-level mutation made in ctx
// (e.g. items cleared).
func (s *ListService) publishListEvent(ctx context.Context, eventType string, groupID, listID uuid.UUID) {
	publishDomainEventFrom(ctx, s.hub, eventType, groupID, map[string]string{"list_id": listID.String()})
}

// listByID reads a list, once per batch of writes (see WithMembershipMemo):
// the item writes of a batch all name the list they are on. Each caller gets
// its own copy.
func (s *ListService) listByID(ctx context.Context, id uuid.UUID) (*models.List, error) {
	memo, _ := ctx.Value(membershipMemoKey{}).(*membershipMemo)
	if list, ok := memo.list(id); ok {
		return &list, nil
	}
	list, err := s.listRepo.GetListByID(ctx, id)
	if err != nil {
		return nil, err
	}
	memo.addList(*list)
	return list, nil
}

func (s *ListService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

func (s *ListService) requireActiveVerifiedUser(u *models.User) error {
	if u == nil {
		return api.ErrUnauthorized
	}
	if !u.IsActive || !u.IsVerified {
		return &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	return nil
}

// CreateList creates a new list within a group.
func (s *ListService) CreateList(ctx context.Context, user *models.User, list *models.List) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return err
	}
	if err := validation.RequiredString(list.Name, "name"); err != nil {
		return &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if err := validation.MaxLength(list.Name, validation.MaxListNameLength, "name"); err != nil {
		return &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if list.Type == "" {
		list.Type = models.DefaultListType
	}
	if !models.IsListType(list.Type) {
		return &api.ValidationError{Field: "type", Message: "unknown list type"}
	}
	if done, err := createOnce(ctx, "list", &list.ID, func(id uuid.UUID) error {
		made, err := s.listRepo.GetListByID(ctx, id)
		if err == nil {
			*list = *made
			s.publishListEvent(ctx, "list:created", list.GroupID, list.ID)
		}
		return err
	}); done || err != nil {
		return err
	}
	if err := s.listRepo.CreateList(ctx, list); err != nil {
		return err
	}
	s.publishListEvent(ctx, "list:created", list.GroupID, list.ID)
	return nil
}

// GetList retrieves a single list by ID, enforcing group membership.
func (s *ListService) GetList(ctx context.Context, user *models.User, listID uuid.UUID) (*models.List, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	list, err := s.listByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}
	return list, nil
}

const listHubPreviewLines = 4

// cardsPager reads the cards of a page of lists without being told which
// lists are on it, so both are asked together.
type cardsPager interface {
	ListCardsOfPage(ctx context.Context, groupID uuid.UUID, limit, offset, perList int) (map[uuid.UUID]models.ListCard, error)
}

// ListLists returns all lists for a group the user belongs to, each with
// the first lines of its items and how many it has.
func (s *ListService) ListLists(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset int) ([]models.List, error) {
	var lists []models.List
	var cards map[uuid.UUID]models.ListCard
	pages, together := s.listRepo.(cardsPager)
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			lists, err = s.ListListsWithoutPreviews(ctx, user, groupID, limit, offset)
			return err
		},
		func(ctx context.Context) error {
			if together {
				cards, _ = pages.ListCardsOfPage(ctx, groupID, limit, offset, listHubPreviewLines)
			}
			return nil
		})
	if err != nil || len(lists) == 0 {
		return lists, err
	}
	if !together {
		ids := make([]uuid.UUID, len(lists))
		for i := range lists {
			ids[i] = lists[i].ID
		}
		cards, _ = s.listRepo.ListCardsByListIDs(ctx, ids, listHubPreviewLines)
	}
	if cards == nil {
		return lists, nil
	}
	for i := range lists {
		card := cards[lists[i].ID]
		lists[i].ItemPreview = card.Preview
		lists[i].ItemCount = &card.Items
	}
	return lists, nil
}

// SyncLists answers the household's lists with their items, except those of
// the lists the reader holds as they are: held are the sums of the tags of
// their lines there (models.ListItem.Tag, modulo 2^52), one for each list, in
// any order. One request then says what changed anywhere on the lists since
// they were last read.
func (s *ListService) SyncLists(ctx context.Context, user *models.User, groupID uuid.UUID, held []int64) ([]models.SyncedList, error) {
	var lists []models.List
	states := map[uuid.UUID]repositories.ListState{}
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			lists, err = s.ListListsWithoutPreviews(ctx, user, groupID, syncedLists, 0)
			return err
		},
		func(ctx context.Context) (err error) {
			states, err = s.listRepo.ListStates(ctx, groupID, syncedLists)
			return err
		})
	if err != nil {
		return nil, err
	}
	out := make([]models.SyncedList, len(lists))
	var changed []uuid.UUID
	reading := 0
	for i, list := range lists {
		state := states[list.ID]
		list.ItemCount = &state.Items
		out[i].List = list
		switch {
		case state.Items == 0:
			out[i].Items = &[]models.ListItem{}
		case slices.Contains(held, state.Tags):
		case reading+state.Items > maxSyncedItems:
			out[i].Later = true
		default:
			changed = append(changed, list.ID)
			reading += state.Items
		}
	}
	if len(changed) == 0 {
		return out, nil
	}
	items, err := s.listRepo.ListItemsByListIDs(ctx, changed)
	if err != nil {
		return nil, fmt.Errorf("failed to list items: %w", err)
	}
	for i := range out {
		if slices.Contains(changed, out[i].ID) {
			its := items[out[i].ID]
			if its == nil {
				its = []models.ListItem{}
			}
			out[i].Items, out[i].ItemCount = &its, new(len(its))
		}
	}
	return out, nil
}

const (
	// syncedLists is how many of a household's lists SyncLists answers: a full
	// answer says that there may be more.
	syncedLists = 200
	// maxSyncedItems is how many lines it answers at most.
	maxSyncedItems = 5000
)

// ListListsWithoutPreviews is ListLists for a caller that reads the items
// itself (the widget snapshot): the lists without their preview lines.
func (s *ListService) ListListsWithoutPreviews(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset int) ([]models.List, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.listRepo.ListListsByGroup(ctx, groupID, limit, offset)
}

// UpdateList renames a list and, when listType names one, changes its type.
// A rename sends no type (or an empty one): the list keeps its own.
func (s *ListService) UpdateList(ctx context.Context, user *models.User, listID uuid.UUID, name string, listType *string) (*models.List, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	list, err := s.listRepo.GetListByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}
	if err := validation.RequiredString(name, "name"); err != nil {
		return nil, &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if err := validation.MaxLength(name, validation.MaxListNameLength, "name"); err != nil {
		return nil, &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if listType != nil && *listType != "" {
		if !models.IsListType(*listType) {
			return nil, &api.ValidationError{Field: "type", Message: "unknown list type"}
		}
		list.Type = *listType
	}
	list.Name = name
	if err := s.listRepo.UpdateList(ctx, list); err != nil {
		return nil, fmt.Errorf("failed to update list: %w", err)
	}
	s.publishListEvent(ctx, "list:updated", list.GroupID, list.ID)
	return list, nil
}

// SetListReminder schedules (or clears, with nil) a one-time household
// reminder for a list. A new time resets any earlier delivery so it fires again.
func (s *ListService) SetListReminder(ctx context.Context, user *models.User, listID uuid.UUID, remindAt *time.Time) (*models.List, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	list, err := s.listRepo.GetListByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}
	// A time already past is kept: a reminder set offline, or a minute
	// ahead, reaches the server after its time, and the reminder job then
	// sends it at once. Refusing it failed the queued change while the app
	// showed the reminder as set.
	if remindAt != nil {
		utc := remindAt.UTC()
		remindAt = &utc
	}
	if err := s.listRepo.SetListReminder(ctx, listID, remindAt); err != nil {
		return nil, fmt.Errorf("failed to set list reminder: %w", err)
	}
	list.RemindAt = remindAt
	list.ReminderSentAt = nil
	s.publishListEvent(ctx, "list:updated", list.GroupID, list.ID)
	return list, nil
}

// DeleteList hard-deletes a list and all its items.
func (s *ListService) DeleteList(ctx context.Context, user *models.User, listID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	list, err := s.listRepo.GetListByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return err
	}
	photos, err := s.listRepo.HardDeleteList(ctx, listID)
	if err != nil {
		return err
	}
	s.publishListEvent(ctx, "list:deleted", list.GroupID, list.ID)
	if s.attachments != nil && len(photos) > 0 {
		if err := s.attachments.DeleteOrphaned(ctx, list.GroupID, photos); err != nil {
			// The list is gone; failing the request would only make the app
			// retry a delete that 404s.
			log.Warn().Err(err).Str("list_id", listID.String()).Msg("delete item photos of a deleted list")
		}
	}
	return nil
}

// CreateItem adds a new item to a list.
func (s *ListService) CreateItem(ctx context.Context, user *models.User, item *models.ListItem) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	if item.Quantity <= 0 {
		item.Quantity = 1
	}
	// Append at the end of the list (the repo resolves the sentinel to max+1).
	item.Position = -1
	wrong := checkItem(item)
	if item.ID == uuid.Nil {
		add := *item
		add.ID = replay.Next(ctx, "list item")
		change := &repositories.ItemChange{ListID: item.ListID, New: &add}
		list, err := s.changeItemAhead(ctx, user, change, wrong)
		if err == nil {
			*item = change.Item
			s.publishItem(ctx, "list:item_created", list.GroupID, item)
			s.tellOfItem(ctx, list, user, item.Name)
		}
		if !errors.Is(err, trip.ErrWaits) {
			return err
		}
	}
	list, err := s.listByID(ctx, item.ListID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return &api.NotFoundError{Resource: "list", ID: item.ListID.String()}
		}
		return fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return err
	}
	if wrong != nil {
		return wrong
	}
	if done, err := createOnce(ctx, "list item", &item.ID, func(id uuid.UUID) error {
		// A housemate may have deleted it since: it stays deleted.
		made, err := s.listRepo.GetItemEvenDeleted(ctx, id)
		if err == nil {
			*item = *made
			s.publishItem(ctx, "list:item_created", list.GroupID, item)
		}
		return err
	}); done || err != nil {
		return err
	}
	if err := s.listRepo.CreateItem(ctx, item); err != nil {
		return err
	}
	s.publishItem(ctx, "list:item_created", list.GroupID, item)
	s.tellOfItem(ctx, list, user, item.Name)
	return nil
}

// GetItem retrieves a single list item by ID.
func (s *ListService) GetItem(ctx context.Context, user *models.User, itemID uuid.UUID) (*models.ListItem, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	item, err := s.listRepo.GetItemByID(ctx, itemID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list item", ID: itemID.String()}
		}
		return nil, fmt.Errorf("failed to get item: %w", err)
	}
	list, err := s.listByID(ctx, item.ListID)
	if err != nil {
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}
	return item, nil
}

// PatchItem applies patch to item itemID as it is now and saves the result.
// When the item has changed since the edit was begun it is answered as
// conflict, and nothing is saved.
func (s *ListService) PatchItem(ctx context.Context, user *models.User, listID, itemID uuid.UUID, patch *models.ItemPatch) (saved, conflict *models.ListItem, err error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, nil, err
	}
	// What the patch sets is checked by itself, with a line that is fine
	// where it says nothing.
	alone := models.ListItem{Name: "-", Quantity: 1}
	patch.Apply(&alone)
	change := &repositories.ItemChange{ListID: listID, ItemID: itemID, Patch: patch}
	list, err := s.changeItemAhead(ctx, user, change, checkItem(&alone))
	if err == nil {
		s.publishItem(ctx, "list:item_updated", list.GroupID, &change.Item)
		return &change.Item, nil, nil
	}
	if !errors.Is(err, trip.ErrWaits) {
		return nil, nil, err
	}

	item, list, err := s.itemToChange(ctx, user, listID, itemID)
	if err != nil {
		return nil, nil, err
	}
	if patch.Outdated(item) {
		return nil, item, nil
	}
	before := *item
	patch.Apply(item)
	// A chore's supplies went on lists with an amount of nothing once: such a
	// line can still be ticked off and edited.
	checked := *item
	if checked.Quantity == before.Quantity {
		checked.Quantity = 1
	}
	if err := checkItem(&checked); err != nil {
		return nil, nil, err
	}
	// A tick in this edit is this person's (the household feed says who).
	item.CheckedBy = &user.ID
	// Only what the edit changed is written: a housemate's tick or note saved
	// since the item was read stays.
	if err := s.listRepo.UpdateItemFields(ctx, &before, item); err != nil {
		if errors.Is(err, pgx.ErrNoRows) { // a housemate deleted it just now
			return nil, nil, &api.NotFoundError{Resource: "list item", ID: itemID.String()}
		}
		return nil, nil, err
	}
	s.publishItem(ctx, "list:item_updated", list.GroupID, item)
	return item, nil, nil
}

// itemToChange reads an item and the list it is on, which user must live
// with. listID is the list the request names, read at the same time; an item
// that has another keeps its own.
func (s *ListService) itemToChange(ctx context.Context, user *models.User, listID, itemID uuid.UUID) (*models.ListItem, *models.List, error) {
	var item *models.ListItem
	var list *models.List
	var listErr error
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			item, err = s.listRepo.GetItemByID(ctx, itemID)
			if err == pgx.ErrNoRows {
				return &api.NotFoundError{Resource: "list item", ID: itemID.String()}
			}
			if err != nil {
				return fmt.Errorf("failed to get item: %w", err)
			}
			return nil
		},
		func(ctx context.Context) error {
			list, listErr = s.listByID(ctx, listID)
			return nil
		})
	if err != nil {
		return nil, nil, err
	}
	if item.ListID != listID {
		list, listErr = s.listByID(ctx, item.ListID)
	}
	if listErr != nil {
		return nil, nil, fmt.Errorf("failed to get list: %w", listErr)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, nil, err
	}
	return item, list, nil
}

// DeleteItem soft-deletes a list item.
func (s *ListService) DeleteItem(ctx context.Context, user *models.User, listID, itemID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	change := &repositories.ItemChange{ListID: listID, ItemID: itemID, Delete: true}
	list, err := s.changeItemAhead(ctx, user, change, nil)
	if err == nil {
		s.publishItem(ctx, "list:item_deleted", list.GroupID, &change.Item)
	}
	if !errors.Is(err, trip.ErrWaits) {
		return err
	}

	item, list, err := s.itemToChange(ctx, user, listID, itemID)
	if err != nil {
		return err
	}
	if err := s.listRepo.SoftDeleteItem(ctx, itemID); err != nil {
		return err
	}
	s.publishItem(ctx, "list:item_deleted", list.GroupID, item)
	return nil
}

// RestoreItem undoes the soft delete of an item on listID (an undo in the
// app). The row comes back with its id, position, checked state and photos.
// Idempotent: restoring an item that is not deleted returns it unchanged and
// publishes nothing. Housemates' apps refetch on the item_created event, which
// apps that predate this route already handle.
func (s *ListService) RestoreItem(ctx context.Context, user *models.User, listID, itemID uuid.UUID) (*models.ListItem, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	list, err := s.listRepo.GetListByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}
	item, restored, err := s.listRepo.RestoreItem(ctx, listID, itemID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list item", ID: itemID.String()}
		}
		return nil, fmt.Errorf("failed to restore item: %w", err)
	}
	if restored {
		s.publishItem(ctx, "list:item_created", list.GroupID, item)
	}
	return item, nil
}

// ListItems returns all items in a list, enforcing group membership.
func (s *ListService) ListItems(ctx context.Context, user *models.User, listID uuid.UUID, limit, offset int) ([]models.ListItem, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	var items []models.ListItem
	err := trip.Together(ctx,
		func(ctx context.Context) error {
			_, err := s.GetList(ctx, user, listID)
			return err
		},
		func(ctx context.Context) (err error) {
			items, err = s.listRepo.ListItemsByList(ctx, listID, limit, offset)
			return err
		})
	if err != nil {
		return nil, err
	}
	return items, nil
}

// OpenItemsOfNewestLists returns the first show open items of each of the
// household's newest lists, those ListListsWithoutPreviews answers with, and
// how many open items are among its first window items, keyed by list id,
// checking membership once.
func (s *ListService) OpenItemsOfNewestLists(ctx context.Context, user *models.User, groupID uuid.UUID, newest, window, show int) (map[uuid.UUID]models.OpenListItems, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.listRepo.OpenItemsOfNewestLists(ctx, groupID, newest, window, show)
}

// ClearItems removes all active items, or only checked items, from a list.
func (s *ListService) ClearItems(ctx context.Context, user *models.User, listID uuid.UUID, onlyChecked bool) ([]uuid.UUID, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	list, err := s.listByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}
	ids, err := s.listRepo.SoftDeleteItemsByList(ctx, listID, onlyChecked)
	if err != nil {
		return nil, err
	}
	if len(ids) > 0 {
		publishDomainEventFrom(ctx, s.hub, "list:items_cleared", list.GroupID, namingItems(map[string]string{"list_id": listID.String()}, ids))
	}
	return ids, nil
}

// AddItemAmount adds an amount to an existing matching item or creates it.
// canonicalItemID is the grocery link of the words added, when known.
func (s *ListService) AddItemAmount(ctx context.Context, user *models.User, listID uuid.UUID, name string, amount float64, unit, note string, canonicalItemID *uuid.UUID, links models.ListItemLinks) (*models.ListItem, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	name = strings.TrimSpace(name)
	unit = strings.TrimSpace(unit)
	note = strings.TrimSpace(note)
	if name == "" {
		return nil, &api.ValidationError{Field: "name", Message: "item name is required"}
	}
	if amount <= 0 {
		return nil, &api.ValidationError{Field: "amount", Message: "amount must be greater than zero"}
	}
	add := &models.ListItem{
		ListID:          listID,
		Name:            name,
		Quantity:        amount,
		Unit:            unit,
		Note:            note,
		CanonicalItemID: canonicalItemID,
		ForMealPlanID:   links.ForMealPlanID,
		ForChoreID:      links.ForChoreID,
		AddedBy:         &user.ID,
		Position:        -1, // append at the end (repo resolves to max+1)
	}
	if id := replay.Next(ctx, "list item"); id != uuid.Nil {
		topUp := *add
		topUp.ID = id
		change := &repositories.ItemChange{ListID: listID, TopUp: &topUp, Max: maxItemQuantity}
		list, err := s.changeItemAhead(ctx, user, change, checkItemNumbers(&topUp))
		if err == nil {
			s.tellAmountAdded(ctx, list, user, &change.Item, change.Made)
			return &change.Item, nil
		}
		if !errors.Is(err, trip.ErrWaits) {
			return nil, err
		}
	}
	list, err := s.listByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}

	// The open line of that name gets the amount (a note someone wrote stays;
	// a line without one takes this one), else a new line is made. Adds and
	// removals of one name wait for each other, so each one counts and two
	// never make two lines.
	var made *models.ListItem
	if done, err := createOnce(ctx, "list item", &add.ID, func(id uuid.UUID) (err error) {
		made, err = s.listRepo.GetItemEvenDeleted(ctx, id)
		if err == nil {
			s.publishItem(ctx, "list:item_created", list.GroupID, made)
		}
		return err
	}); done || err != nil {
		return made, err
	}
	item, created, err := s.listRepo.AddAmountByName(ctx, add, checkItemNumbers)
	if err != nil {
		var invalid *api.ValidationError
		if errors.As(err, &invalid) {
			return nil, err
		}
		return nil, fmt.Errorf("failed to add item: %w", err)
	}
	s.tellAmountAdded(ctx, list, user, item, created)
	return item, nil
}

func (s *ListService) tellAmountAdded(ctx context.Context, list *models.List, user *models.User, item *models.ListItem, made bool) {
	event := "list:item_updated"
	if made {
		event = "list:item_created"
	}
	s.publishItem(ctx, event, list.GroupID, item)
	s.queueListItemNotification(ctx, list, user, item.Name)
}

// ListItemAmountInput is a single item to add or merge in AddItemsBatch.
type ListItemAmountInput struct {
	Name            string
	Amount          float64
	Unit            string
	Note            string
	CanonicalItemID *uuid.UUID
}

// groceryWord is a name as the household's grocery words are written.
func groceryWord(name string) string {
	return strings.Join(strings.Fields(strings.ToLower(name)), " ")
}

// AddItemsBatch adds or merges multiple items into a list, all of them or
// none. One without a grocery link is linked by its name when the household
// knows it.
func (s *ListService) AddItemsBatch(ctx context.Context, user *models.User, listID uuid.UUID, inputs []ListItemAmountInput) ([]models.ListItem, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if len(inputs) == 0 {
		return nil, nil
	}

	list, err := s.listByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}

	adds := make([]models.ListItem, 0, len(inputs))
	words := repositories.GroceryWords{GroupID: list.GroupID}
	for _, input := range inputs {
		name := strings.TrimSpace(input.Name)
		if name == "" {
			return nil, &api.ValidationError{Field: "name", Message: "item name is required"}
		}
		if input.Amount <= 0 {
			return nil, &api.ValidationError{Field: "amount", Message: "amount must be greater than zero"}
		}
		adds = append(adds, models.ListItem{
			Name:            name,
			Quantity:        input.Amount,
			Unit:            strings.TrimSpace(input.Unit),
			Note:            strings.TrimSpace(input.Note),
			CanonicalItemID: input.CanonicalItemID,
			AddedBy:         &user.ID,
			Position:        -1, // append at the end (repo resolves to max+1)
		})
		words.Words = append(words.Words, groceryWord(name))
	}
	// All of them or none, and once for the request: sent again because its
	// answer was lost, it is answered with the lines its amounts went onto.
	batch := replay.ID(ctx, "list item batch")
	added, again, err := s.listRepo.AddAmounts(ctx, batch, user.ID, listID, adds, words, checkItemNumbers)
	if err != nil {
		var invalid *api.ValidationError
		if errors.As(err, &invalid) {
			return nil, err
		}
		return nil, fmt.Errorf("failed to add items: %w", err)
	}
	result := make([]models.ListItem, 0, len(added))
	for i := range added {
		item := &added[i].Item
		event := "list:item_updated"
		if added[i].Created || again {
			event = "list:item_created"
		}
		s.publishItem(ctx, event, list.GroupID, item)
		if !again {
			s.queueListItemNotification(ctx, list, user, item.Name)
		}
		result = append(result, *item)
	}
	return result, nil
}

// RemoveItemAmount removes an amount from a matching item, deleting it at zero.
func (s *ListService) RemoveItemAmount(ctx context.Context, user *models.User, listID uuid.UUID, name string, amount float64, unit string) (*models.ListItem, bool, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, false, err
	}
	name = strings.TrimSpace(name)
	unit = strings.TrimSpace(unit)
	if name == "" {
		return nil, false, &api.ValidationError{Field: "name", Message: "item name is required"}
	}
	if amount <= 0 {
		return nil, false, &api.ValidationError{Field: "amount", Message: "amount must be greater than zero"}
	}
	// Taken off in place, waiting for other adds and removals of the name.
	var list *models.List
	var refused error
	item, removed, err := s.listRepo.RemoveAmountByName(ctx, listID, name, unit, amount, func(l *models.List) error {
		list = l
		refused = s.requireMembership(ctx, user.ID, l.GroupID)
		return refused
	})
	switch {
	case refused != nil:
		return nil, false, refused
	case errors.Is(err, pgx.ErrNoRows) && list == nil:
		return nil, false, &api.NotFoundError{Resource: "list", ID: listID.String()}
	case errors.Is(err, pgx.ErrNoRows):
		return nil, false, nil
	case err != nil:
		return nil, false, fmt.Errorf("failed to remove item: %w", err)
	}
	if removed {
		s.publishItem(ctx, "list:item_deleted", list.GroupID, item)
		return item, true, nil
	}
	s.publishItem(ctx, "list:item_updated", list.GroupID, item)
	return item, false, nil
}

// ReorderItems updates the position of items within a list to match the provided order.
func (s *ListService) ReorderItems(ctx context.Context, user *models.User, listID uuid.UUID, itemIDs []uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	var list *models.List
	var items []models.ListItem
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			if list, err = s.listByID(ctx, listID); err != nil {
				if err == pgx.ErrNoRows {
					return &api.NotFoundError{Resource: "list", ID: listID.String()}
				}
				return fmt.Errorf("failed to get list: %w", err)
			}
			return s.requireMembership(ctx, user.ID, list.GroupID)
		},
		// Verify all items belong to the list. Use a high limit to cover all items.
		func(ctx context.Context) (err error) {
			if len(itemIDs) == 0 {
				return nil
			}
			if items, err = s.listRepo.ListItemsByList(ctx, listID, 10000, 0); err != nil {
				return fmt.Errorf("failed to list items: %w", err)
			}
			return nil
		})
	if err != nil || len(itemIDs) == 0 {
		return err
	}
	itemSet := make(map[uuid.UUID]struct{}, len(items))
	for _, it := range items {
		itemSet[it.ID] = struct{}{}
	}
	// An id that is not a live item of this list is skipped, not refused: a
	// reorder queued offline names items a housemate has since deleted, and
	// refusing it would throw away the order of every other item. Only the
	// list's own items move.
	batch := make([]models.ListItem, 0, len(itemIDs))
	for _, id := range itemIDs {
		if _, ok := itemSet[id]; !ok {
			continue
		}
		batch = append(batch, models.ListItem{ID: id, Position: len(batch)})
	}
	if err := s.listRepo.BatchUpdateItemPositions(ctx, batch); err != nil {
		return err
	}
	moved := make([]uuid.UUID, len(batch))
	for i := range batch {
		moved[i] = batch[i].ID
	}
	publishDomainEventFrom(ctx, s.hub, "list:items_reordered", list.GroupID, namingItems(map[string]string{"list_id": listID.String()}, moved))
	return nil
}

// maxItemQuantity is the most list_items.quantity (NUMERIC(12,3)) holds.
const maxItemQuantity = 999_999_999

// checkItemNumbers refuses an item whose numbers do not fit its columns: a
// quantity over NUMERIC(12,3), a price or position outside INTEGER, or a
// negative price. Every item write goes through it, so an amount added to an
// existing line is checked as the sum it makes.
func checkItem(item *models.ListItem) error {
	if err := validation.RequiredString(item.Name, "name"); err != nil {
		return &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if err := validation.MaxLength(item.Name, validation.MaxItemNameLength, "name"); err != nil {
		return &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if item.Note != "" {
		if err := validation.MaxLength(item.Note, validation.MaxDescriptionLength, "note"); err != nil {
			return &api.ValidationError{Field: "note", Message: err.Error()}
		}
	}
	if item.Quantity <= 0 {
		return &api.ValidationError{Field: "quantity", Message: "quantity must be greater than zero"}
	}
	return checkItemNumbers(item)
}

func checkItemNumbers(item *models.ListItem) error {
	if item.Quantity > maxItemQuantity {
		return &api.ValidationError{Field: "quantity", Message: "quantity is too large"}
	}
	if item.PriceCents != nil && (*item.PriceCents < 0 || *item.PriceCents > math.MaxInt32) {
		return &api.ValidationError{Field: "price_cents", Message: "price must be between 0 and 21474836.47"}
	}
	if item.Position > math.MaxInt32 {
		return &api.ValidationError{Field: "position", Message: "position is too large"}
	}
	return nil
}

func (s *ListService) CreateShoppingLocation(ctx context.Context, user *models.User, location *models.ShoppingLocation) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	location.Name = strings.TrimSpace(location.Name)
	if location.Name == "" {
		return &api.ValidationError{Field: "name", Message: "location name is required"}
	}
	if location.SortOrder < math.MinInt32 || location.SortOrder > math.MaxInt32 {
		return &api.ValidationError{Field: "sort_order", Message: "sort_order is out of range"}
	}
	if err := s.requireMembership(ctx, user.ID, location.GroupID); err != nil {
		return err
	}
	if err := s.listRepo.CreateShoppingLocation(ctx, location); err != nil {
		return err
	}
	publishDomainEvent(s.hub, "store:created", location.GroupID, map[string]string{"store_id": location.ID.String()})
	return nil
}

func (s *ListService) ListShoppingLocations(ctx context.Context, user *models.User, groupID uuid.UUID) ([]models.ShoppingLocation, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.listRepo.ListShoppingLocationsByGroup(ctx, groupID)
}

func (s *ListService) CreateProduct(ctx context.Context, user *models.User, product *models.Product) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	product.Name = strings.TrimSpace(product.Name)
	product.Barcode = strings.TrimSpace(product.Barcode)
	product.Unit = strings.TrimSpace(product.Unit)
	if product.Name == "" {
		return &api.ValidationError{Field: "name", Message: "product name is required"}
	}
	if product.MinStock < 0 || product.InStock < 0 {
		return &api.ValidationError{Field: "stock", Message: "stock amounts cannot be negative"}
	}
	if product.MinStock > maxItemQuantity || product.InStock > maxItemQuantity {
		return &api.ValidationError{Field: "stock", Message: "stock amounts are too large"}
	}
	if err := s.requireMembership(ctx, user.ID, product.GroupID); err != nil {
		return err
	}
	if err := s.listRepo.CreateProduct(ctx, product); err != nil {
		return err
	}
	publishDomainEvent(s.hub, "product:created", product.GroupID, map[string]string{"product_id": product.ID.String()})
	return nil
}

func (s *ListService) ListProducts(ctx context.Context, user *models.User, groupID uuid.UUID) ([]models.Product, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.listRepo.ListProductsByGroup(ctx, groupID)
}

// SearchProducts searches products by name within a group.
func (s *ListService) SearchProducts(ctx context.Context, user *models.User, groupID uuid.UUID, query string) ([]models.Product, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	query = strings.TrimSpace(query)
	if query == "" {
		return s.listRepo.ListProductsByGroup(ctx, groupID)
	}
	return s.listRepo.SearchProducts(ctx, groupID, query, 20)
}

// CostSummary represents the cost breakdown for a list.
type CostSummary struct {
	TotalCents      int `json:"total_cents"`
	EqualShareCents int `json:"equal_share_cents"`
}

// GetCostSummary returns the cost summary for a list.
func (s *ListService) GetCostSummary(ctx context.Context, user *models.User, listID uuid.UUID) (*CostSummary, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	list, err := s.listRepo.GetListByID(ctx, listID)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, fmt.Errorf("failed to get list: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, list.GroupID); err != nil {
		return nil, err
	}

	var totalCents int
	var memberships []models.GroupMembership // for the equal share
	err = trip.Together(ctx,
		func(ctx context.Context) (err error) {
			if totalCents, _, _, err = s.listRepo.CostSummary(ctx, listID); err != nil {
				return fmt.Errorf("failed to get cost summary: %w", err)
			}
			return nil
		},
		func(ctx context.Context) (err error) {
			if memberships, err = s.groupRepo.ListMembershipsByGroup(ctx, list.GroupID); err != nil {
				return fmt.Errorf("failed to get members: %w", err)
			}
			return nil
		})
	if err != nil {
		return nil, err
	}

	memberCount := len(memberships)
	if memberCount == 0 {
		memberCount = 1
	}

	equalShare := totalCents / memberCount
	if totalCents%memberCount != 0 {
		equalShare++ // round up
	}

	return &CostSummary{
		TotalCents:      totalCents,
		EqualShareCents: equalShare,
	}, nil
}

// GenerateExpenseFromList records an expense for a list's priced items: paid
// by the caller, in the household's currency, split equally between the
// members, as the cost summary shows it. Each priced item is charged once:
// a second generate charges only the items added (or priced) since, and with
// none, from another phone or a retry, answers the expense already recorded,
// with created false.
func (s *ListService) GenerateExpenseFromList(ctx context.Context, user *models.User, listID uuid.UUID, description string) (expense *models.Expense, created bool, err error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, false, err
	}
	guard, ok := s.listRepo.(generatedExpenseGuard)
	if s.expenses == nil || !ok {
		return nil, false, fmt.Errorf("generate expense: no finance service")
	}
	var charge repositories.ListCharge
	err = guard.GenerateExpenseOnce(ctx, listID, func(now repositories.ListCharge) (*models.Expense, []models.Split, error) {
		charge = now
		if err := s.requireMembership(ctx, user.ID, now.List.GroupID); err != nil {
			return nil, nil, err
		}
		if now.TotalCents == 0 {
			if now.Last != nil {
				return nil, nil, nil
			}
			return nil, nil, &api.ValidationError{Field: "list", Message: "list has no priced items"}
		}
		e, splits, err := s.expenses.EqualExpense(user.ID, now.TotalCents, now.Group, now.Members)
		if err != nil {
			return nil, nil, err
		}
		e.Category = "groceries"
		e.Description = description
		if e.Description == "" {
			e.Description = "Shopping: " + now.List.Name
		}
		expense = e
		return e, splits, nil
	})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, false, &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return nil, false, err
	}
	if expense != nil {
		s.expenses.ExpenseCreated(ctx, user.ID, expense)
		publishListItemsCharged(ctx, s.hub, charge.List.GroupID, listID)
		return expense, true, nil
	}
	expense, err = s.expenses.GetExpense(ctx, user.ID, *charge.Last)
	if err != nil {
		return nil, false, err
	}
	return expense, false, nil
}

// ShoppingTripList groups full list items by list for a shopping trip.
type ShoppingTripList struct {
	ListID   uuid.UUID         `json:"list_id"`
	ListName string            `json:"list_name"`
	Items    []models.ListItem `json:"items"`
}

// GetShoppingTrip combines items from multiple lists into a grouped shopping trip.
func (s *ListService) GetShoppingTrip(ctx context.Context, user *models.User, listIDs []uuid.UUID) ([]ShoppingTripList, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if len(listIDs) == 0 {
		return nil, nil
	}

	listByID := make(map[uuid.UUID]models.List, len(listIDs))
	var itemsByList map[uuid.UUID][]models.ListItem
	err := trip.Together(ctx, func(ctx context.Context) error {
		lists, err := s.listRepo.GetListsByIDs(ctx, listIDs)
		if err != nil {
			return fmt.Errorf("failed to get lists: %w", err)
		}
		groupIDs := make(map[uuid.UUID]struct{})
		for _, list := range lists {
			listByID[list.ID] = list
			groupIDs[list.GroupID] = struct{}{}
		}
		for _, listID := range listIDs {
			if _, ok := listByID[listID]; !ok {
				return &api.NotFoundError{Resource: "list", ID: listID.String()}
			}
		}
		for groupID := range groupIDs {
			if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
				return err
			}
		}
		return nil
	}, func(ctx context.Context) (err error) {
		if itemsByList, err = s.listRepo.ListItemsByListIDs(ctx, listIDs); err != nil {
			return fmt.Errorf("failed to list items: %w", err)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}

	result := make([]ShoppingTripList, 0, len(listIDs))
	for _, listID := range listIDs {
		list := listByID[listID]
		result = append(result, ShoppingTripList{
			ListID:   list.ID,
			ListName: list.Name,
			Items:    itemsByList[list.ID],
		})
	}
	return result, nil
}

// BulkCompleteItems marks multiple list items as checked.
func (s *ListService) BulkCompleteItems(ctx context.Context, user *models.User, itemIDs []uuid.UUID) (int, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return 0, err
	}
	if len(itemIDs) == 0 {
		return 0, nil
	}

	completed, err := s.listRepo.BulkMarkItemsChecked(ctx, user.ID, itemIDs)
	if err != nil {
		return 0, fmt.Errorf("failed to bulk complete items: %w", err)
	}
	// Like ticking each one: other devices and home screen widgets refresh.
	for _, ref := range completed {
		publishListItemEvent(s.hub, "list:item_updated", ref.GroupID, ref.ListID, ref.ItemID)
	}
	return len(completed), nil
}

// SetListArchived archives or unarchives a list.
func (s *ListService) SetListArchived(ctx context.Context, user *models.User, listID uuid.UUID, archived bool) error {
	list, err := s.GetList(ctx, user, listID)
	if err != nil {
		return err
	}
	if err := s.listRepo.SetListArchived(ctx, listID, user.ID, archived); err != nil {
		return err
	}
	s.publishListEvent(ctx, "list:archived", list.GroupID, listID)
	return nil
}

func (s *ListService) ClaimItem(ctx context.Context, user *models.User, listID, itemID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	item, list, err := s.itemToChange(ctx, user, listID, itemID)
	if err != nil {
		return err
	}
	if item.ListID != listID {
		return &api.NotFoundError{Resource: "list item", ID: itemID.String()}
	}
	if item.Checked {
		// A housemate bought it first: nothing is left to claim.
		return &api.ConflictError{Message: "this item is already bought"}
	}
	if err := s.listRepo.ClaimItem(ctx, listID, itemID, user.ID); err != nil {
		return err
	}
	s.publishItem(ctx, "list:item_claimed", list.GroupID, item)
	return nil
}

func (s *ListService) UnclaimItem(ctx context.Context, user *models.User, listID, itemID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	item, list, err := s.itemToChange(ctx, user, listID, itemID)
	if err != nil {
		return err
	}
	if item.ListID != listID {
		return &api.NotFoundError{Resource: "list item", ID: itemID.String()}
	}
	if err := s.listRepo.UnclaimItem(ctx, listID, itemID, user.ID); err != nil {
		return err
	}
	s.publishItem(ctx, "list:item_unclaimed", list.GroupID, item)
	return nil
}

func (s *ListService) ListRepo() repositories.ListRepo {
	return s.listRepo
}
