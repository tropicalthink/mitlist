package services

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// NotificationService provides business logic for notifications.
type NotificationService struct {
	notificationRepo repositories.NotificationRepo
	activityRepo     repositories.ActivityRepo
	groupRepo        repositories.GroupRepo
	pushService      PushService
	mailService      MailService // optional; nil means email channel is disabled
	hub              *sse.Hub    // optional; nil disables SSE broadcasts
	log              *logger.Logger
	// letters carries what must reach someone (mustReachTypes); nil sends it
	// like the rest.
	letters *Letters
}

// SetHub injects the SSE hub so newly persisted notifications broadcast to the
// household in real time. Without a hub, the in-app feed only updates on manual
// refresh.
func (s *NotificationService) SetHub(h *sse.Hub) { s.hub = h }

// SetLogger enables structured delivery-failure logging. Tests and lightweight
// consumers can omit it without changing dispatch behavior.
func (s *NotificationService) SetLogger(log *logger.Logger) { s.log = log }

// publishNotificationCreated emits a `notification:created` event for the
// group. The payload is intentionally empty: notification rows are per-user, so
// each client refetches its own canonical feed rather than trusting the event
// body (mirrors the pinwall reconcile pattern).
func (s *NotificationService) publishNotificationCreated(groupID uuid.UUID) {
	if s.hub == nil {
		return
	}
	s.hub.Publish(groupID.String(), sse.Event{
		Type:    "notification:created",
		GroupID: groupID.String(),
		Payload: json.RawMessage(`{}`),
	})
}

// NewNotificationService creates a new NotificationService.
func NewNotificationService(
	notificationRepo repositories.NotificationRepo,
	activityRepo repositories.ActivityRepo,
	groupRepo repositories.GroupRepo,
	pushService PushService,
) *NotificationService {
	return &NotificationService{
		notificationRepo: notificationRepo,
		activityRepo:     activityRepo,
		groupRepo:        groupRepo,
		pushService:      pushService,
	}
}

// NewNotificationServiceWithMail creates a NotificationService with email delivery enabled.
func NewNotificationServiceWithMail(
	notificationRepo repositories.NotificationRepo,
	activityRepo repositories.ActivityRepo,
	groupRepo repositories.GroupRepo,
	pushService PushService,
	mailService MailService,
) *NotificationService {
	return &NotificationService{
		notificationRepo: notificationRepo,
		activityRepo:     activityRepo,
		groupRepo:        groupRepo,
		pushService:      pushService,
		mailService:      mailService,
	}
}

// emailEligibleTypes lists notification types that are worth an email. High-frequency
// per-item events (list_item_added, meal_plan_changed) are excluded to avoid inbox
// spam; digests and reminders are included.
var emailEligibleTypes = map[string]bool{
	models.NotificationTypeWeeklyDigest:            true,
	models.NotificationTypeChoreDue:                true,
	models.NotificationTypeChoreDueDayOf:           true,
	models.NotificationTypeExpenseCreated:          true,
	models.NotificationTypeRecurringExpenseCreated: true,
	models.NotificationTypeRecurringExpensePaused:  true,
	models.NotificationTypeSettlementRequested:     true,
	models.NotificationTypePinwallReminder:         true,
	models.NotificationTypeListReminder:            true,
	models.NotificationTypeMovedOut:                true,
	models.NotificationTypeMemberClaim:             true,
	models.NotificationTypeMemberClaimYou:          true,
}

// mustReachTypes go out by push and email whatever the person's switches
// say: "Moved out" (D-82) ends their membership in seven days unless they
// answer, so it must not be lost to a switch turned off long ago.
var mustReachTypes = map[string]bool{
	models.NotificationTypeMovedOut: true,
	// A guest someone says was them keeps the account only by opening the
	// app (D-83).
	models.NotificationTypeMemberClaimYou: true,
}

// NotificationDispatcher is the interface implemented by NotificationService.
// Consuming services accept this interface to avoid import cycles.
type NotificationDispatcher interface {
	DispatchToGroup(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
	DispatchToUsers(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error
}

// notificationTarget is one person a notification goes to by push or email,
// and the payload as they get it.
type notificationTarget struct {
	userID         uuid.UUID
	notificationID uuid.UUID
	payload        models.NotificationPayload
}

// coalescedNotificationTypes are interactive group notifications that fire once
// per edit and therefore spam the household during a planning or entry session
// (seven meal slots, a stack of receipts). Instead of delivering immediately
// they are queued per actor and delivered as one notification when the burst
// ends; see NotificationRepo.QueueActivityNotification for the window.
// List items have their own, older queue (QueueListItemNotification).
var coalescedNotificationTypes = map[string]bool{
	models.NotificationTypeMealPlanChanged: true,
	models.NotificationTypeExpenseCreated:  true,
}

// DispatchToGroup persists in-app notifications and sends push to every group
// member (except actorID) whose preferences allow this type. Persist is
// synchronous (the feed must be reliable); push is fired in the background so it
// never blocks the caller. Best-effort: push errors are logged, not returned.
// Types listed in coalescedNotificationTypes are queued for the activity digest
// instead of being delivered right away.
func (s *NotificationService) DispatchToGroup(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	return s.dispatchToGroup(ctx, groupID, actorID, nType, title, body, payload, false, false)
}

// DispatchToGroupNow delivers immediately even for coalesced types. It exists
// for the activity digest job, which has already waited out the burst; every
// other caller should use DispatchToGroup.
func (s *NotificationService) DispatchToGroupNow(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	return s.dispatchToGroup(ctx, groupID, actorID, nType, title, body, payload, false, true)
}

// DispatchToGroupAndWait is used by scheduled reminders. Unlike interactive
// notifications it waits for push delivery, allowing the job to retry instead
// of permanently acknowledging a provider failure. Scheduled work is never
// coalesced.
func (s *NotificationService) DispatchToGroupAndWait(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	return s.dispatchToGroup(ctx, groupID, actorID, nType, title, body, payload, true, true)
}

func (s *NotificationService) dispatchToGroup(ctx context.Context, groupID, actorID uuid.UUID, nType, title, body string, payload models.NotificationPayload, waitForPush, immediate bool) error {
	if !immediate && coalescedNotificationTypes[nType] && actorID != uuid.Nil && payload.ActorName != "" {
		data, _ := json.Marshal(payload)
		itemName := payload.ItemName
		if itemName == "" {
			itemName = payload.EntityName
		}
		err := s.notificationRepo.QueueActivityNotification(ctx, models.ActivityNotificationBatch{
			GroupID:   groupID,
			ActorID:   actorID,
			Type:      nType,
			ScopeKey:  groupID.String(),
			ActorName: payload.ActorName,
			ItemName:  itemName,
			Title:     title,
			Body:      body,
			Payload:   data,
			// Recipients are not in data (not sent), so they ride beside it.
			RecipientIDs: payload.Recipients,
		})
		if err != nil {
			s.logDispatchFailure(err, groupID, nType, "queue activity notification digest")
			return fmt.Errorf("dispatch: queue activity digest: %w", err)
		}
		return nil
	}
	if nType == models.NotificationTypeListItemAdded && payload.ID != "" && payload.ActorName != "" && payload.EntityName != "" && payload.ItemName != "" {
		listID, err := uuid.Parse(payload.ID)
		if err != nil {
			return fmt.Errorf("dispatch: invalid list id: %w", err)
		}
		names := payload.ItemNames
		if len(names) == 0 {
			names = []string{payload.ItemName}
		}
		if err := s.notificationRepo.QueueListItemNotification(
			ctx, groupID, actorID, listID, payload.ActorName, payload.EntityName, names,
		); err != nil {
			s.logDispatchFailure(err, groupID, nType, "queue list notification digest")
			return fmt.Errorf("dispatch: queue list digest: %w", err)
		}
		return nil
	}
	members, err := s.groupRepo.ListMembershipsByGroup(ctx, groupID)
	if err != nil {
		s.logDispatchFailure(err, groupID, nType, "list notification recipients")
		return fmt.Errorf("dispatch: list members: %w", err)
	}
	to := make([]uuid.UUID, 0, len(members))
	for _, m := range members {
		if m.UserID != actorID && !slices.Contains(payload.Except, m.UserID) &&
			(payload.Recipients == nil || slices.Contains(payload.Recipients, m.UserID)) {
			to = append(to, m.UserID)
		}
	}
	return s.deliver(ctx, to, groupID, nType, title, body, payload, waitForPush)
}

// deliver writes a notification into the inboxes of those of userIDs who
// want its kind, and sends each the pushes and emails they get for it.
func (s *NotificationService) deliver(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload, waitForPush bool) error {
	if len(userIDs) == 0 {
		return nil
	}
	prefs, err := s.notificationRepo.GetPreferencesByGroup(ctx, groupID)
	if err != nil {
		s.logDispatchFailure(err, groupID, nType, "load notification preferences")
		return fmt.Errorf("dispatch: load preferences: %w", err)
	}

	own := s.ownCopies(ctx, userIDs, payload)
	now := time.Now().UTC()
	var rows []models.Notification
	var pushTargets, emailTargets []notificationTarget
	for _, userID := range userIDs {
		pref := prefs[userID]
		if pref == nil {
			pref = models.DefaultNotificationPreference(userID, groupID)
		}
		if !preferenceForType(pref, nType) {
			continue
		}
		theirs := own(userID)
		theirs.InboxOnly = payload.InboxOnly || slices.Contains(payload.Quiet, userID)
		data, _ := json.Marshal(theirs)
		row := models.Notification{
			ID:        uuid.New(),
			UserID:    userID,
			GroupID:   groupID,
			Type:      nType,
			Title:     title,
			Body:      body,
			Data:      data,
			CreatedAt: now,
		}
		rows = append(rows, row)
		target := notificationTarget{userID: userID, notificationID: row.ID, payload: theirs}
		if theirs.InboxOnly {
			continue
		}
		if pref.PushEnabled || mustReachTypes[nType] {
			pushTargets = append(pushTargets, target)
		}
		if (pref.EmailEnabled || mustReachTypes[nType]) && emailEligibleTypes[nType] {
			emailTargets = append(emailTargets, target)
		}
	}
	if len(rows) == 0 {
		return nil
	}
	if err := s.persistNotificationRows(ctx, rows, payload.DedupeKey); err != nil {
		s.logDispatchFailure(err, groupID, nType, "persist notification inbox rows")
		return fmt.Errorf("dispatch: persist: %w", err)
	}
	canonicalizePushTargetIDs(pushTargets, rows)
	s.publishNotificationCreated(groupID)
	if mustReachTypes[nType] && s.letters != nil {
		return s.letters.MustReach(ctx, rows)
	}
	if waitForPush {
		if err := s.deliverPush(pushTargets, title, body, groupID, nType); err != nil {
			return err
		}
	} else {
		s.deliverPushAsync(pushTargets, title, body, groupID, nType)
	}
	s.deliverEmailAsync(emailTargets, groupID, title, body, nType)
	return nil
}

// whereTemplates are the copies whose words name no household: someone who
// lives in several is told which (the param "where").
var whereTemplates = map[string]bool{
	models.NotificationTemplateChoreDueToday:           true,
	models.NotificationTemplateChoresToday:             true,
	models.NotificationTemplateListItemsAdded:          true,
	models.NotificationTemplateExpenseCreated:          true,
	models.NotificationTemplateExpensesCreatedDigest:   true,
	models.NotificationTemplateRecurringExpenseCreated: true,
	models.NotificationTemplateSettlementPaidYou:       true,
	models.NotificationTemplateSettlementYouPaid:       true,
	models.NotificationTemplateSettlementConfirmed:     true,
	models.NotificationTemplateSettlementDeclined:      true,
	models.NotificationTemplateMealPlanChanged:         true,
	models.NotificationTemplateMealPlanChangedDigest:   true,
	models.NotificationTemplatePinwallReminder:         true,
	models.NotificationTemplateListReminder:            true,
}

// ownCopies answers the payload as each person gets it: with the params that
// are theirs alone, and the household's name when they live in several.
func (s *NotificationService) ownCopies(ctx context.Context, userIDs []uuid.UUID, payload models.NotificationPayload) func(uuid.UUID) models.NotificationPayload {
	var several map[uuid.UUID]string
	homes, _ := s.groupRepo.(interface {
		NameForThoseWithSeveral(ctx context.Context, groupID uuid.UUID, userIDs []uuid.UUID) (map[uuid.UUID]string, error)
	})
	if groupID, err := uuid.Parse(payload.GroupID); err == nil && homes != nil && payload.Copy != nil && whereTemplates[payload.Copy.Template] {
		if several, err = homes.NameForThoseWithSeveral(ctx, groupID, userIDs); err != nil && s.log != nil {
			// The words are right without it.
			s.log.Warn().Err(err).Str("group_id", payload.GroupID).Msg("notification goes out without the household's name")
		}
	}
	return func(userID uuid.UUID) models.NotificationPayload {
		each, where := payload.Each[userID], several[userID]
		if payload.Copy == nil || (len(each) == 0 && where == "") {
			return payload
		}
		params := maps.Clone(payload.Copy.Params)
		if params == nil {
			params = map[string]string{}
		}
		maps.Copy(params, each)
		if where != "" {
			params["where"] = where
		}
		theirs := payload
		theirs.Copy = models.NewNotificationCopy(payload.Copy.Template, params)
		return theirs
	}
}

// A flush only brings forward what would go out by itself a while later, so
// none of these waits for the disk.

// FlushListItemDigest releases any queued list-item digest for this user and
// list so the digest job delivers it on its next run. Called when the person
// leaves the list screen after adding items; a no-op when nothing is queued.
// Only the caller's own batches are affected, so no membership check is needed.
func (s *NotificationService) FlushListItemDigest(ctx context.Context, userID, listID uuid.UUID) error {
	told(ctx, userID)
	return s.notificationRepo.FlushListNotificationBatches(trip.Unhurried(ctx), userID, listID)
}

// FlushActivityDigest releases the caller's queued digest of one coalesced type
// in a group (for example their meal plan edits) so the digest job delivers it
// on its next run. Called when the person leaves the screen where they made the
// changes; a no-op when nothing is queued. Only the caller's own batches are
// affected, so no membership check is needed.
func (s *NotificationService) FlushActivityDigest(ctx context.Context, userID, groupID uuid.UUID, nType string) error {
	if !coalescedNotificationTypes[nType] {
		return &api.ValidationError{Field: "type", Message: "not a batched notification type"}
	}
	told(ctx, userID)
	return s.notificationRepo.FlushActivityNotificationBatches(trip.Unhurried(ctx), userID, groupID, nType)
}

// FlushAllDigests releases every queued digest of the caller: list items in any
// list and every coalesced activity type in any group. Called when the app goes
// to the background, which ends whatever editing session was open, so the
// household gets its one summary right away instead of after the fallback
// window. A no-op when nothing is queued.
func (s *NotificationService) FlushAllDigests(ctx context.Context, userID uuid.UUID) error {
	told(ctx, userID)
	return s.notificationRepo.FlushAllNotificationBatches(trip.Unhurried(ctx), userID)
}

// DispatchToUsers persists in-app notifications and sends push to the specified
// users (e.g. a single assignee for a chore reminder). Preference-checked per user.
// Persist is synchronous; push is background best-effort.
func (s *NotificationService) DispatchToUsers(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	return s.dispatchToUsers(ctx, userIDs, groupID, nType, title, body, payload, false)
}

// DispatchToUsersAndWait is the scheduled-job variant of DispatchToUsers.
func (s *NotificationService) DispatchToUsersAndWait(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload) error {
	return s.dispatchToUsers(ctx, userIDs, groupID, nType, title, body, payload, true)
}

// heldOvernightTypes are news a housemate's action sends to chosen people
// (a payment to confirm, its answer). In the household's quiet hours they
// wait for the morning in the activity digest, as housemates' digests do.
var heldOvernightTypes = map[string]bool{
	models.NotificationTypeSettlementRequested: true,
	models.NotificationTypeSettlementConfirmed: true,
	models.NotificationTypeSettlementDeclined:  true,
	models.NotificationTypeMemberJoined:        true,
}

// householdQuietNow reports whether it is night in the household's zone.
func (s *NotificationService) householdQuietNow(ctx context.Context, groupID uuid.UUID) bool {
	zone, err := s.groupRepo.HouseholdTimeZone(ctx, groupID)
	if err != nil {
		return false
	}
	return householdtime.Quiet(time.Now().In(householdtime.Location(zone)))
}

func (s *NotificationService) dispatchToUsers(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID, nType, title, body string, payload models.NotificationPayload, waitForPush bool) error {
	if len(userIDs) == 0 {
		return nil
	}
	if !waitForPush && !payload.InboxOnly && payload.ActorID != uuid.Nil && heldOvernightTypes[nType] && s.householdQuietNow(ctx, groupID) {
		// One batch per entity and audience, so it is replayed as it is.
		scope := nType + ":" + payload.ID
		for _, id := range userIDs {
			scope += ":" + id.String()
		}
		data, _ := json.Marshal(payload)
		err := s.notificationRepo.QueueActivityNotification(ctx, models.ActivityNotificationBatch{
			GroupID:      groupID,
			ActorID:      payload.ActorID,
			Type:         nType,
			ScopeKey:     scope,
			ActorName:    payload.ActorName,
			Title:        title,
			Body:         body,
			Payload:      data,
			RecipientIDs: userIDs,
		})
		if err != nil {
			s.logDispatchFailure(err, groupID, nType, "hold notification for the morning")
			return fmt.Errorf("dispatch: hold for the morning: %w", err)
		}
		return nil
	}
	return s.deliver(ctx, userIDs, groupID, nType, title, body, payload, waitForPush)
}

// pushLetter pushes a stored notification to its person's devices and says
// how many took it (Letters).
func (s *NotificationService) pushLetter(ctx context.Context, id uuid.UUID) (int, error) {
	n, err := s.notificationRepo.GetNotificationByID(ctx, id)
	if err != nil || s.pushService == nil {
		return 0, err
	}
	var payload models.NotificationPayload
	if err := json.Unmarshal(n.Data, &payload); err != nil {
		return 0, err
	}
	return s.sendToUser(n.UserID, pushMessage(id, n.Title, n.Body, payload))
}

// emailLetter mails a stored notification to its person's proven address;
// false when they have none (Letters).
func (s *NotificationService) emailLetter(ctx context.Context, id uuid.UUID) (bool, error) {
	n, err := s.notificationRepo.GetNotificationByID(ctx, id)
	if err != nil || s.mailService == nil {
		return false, err
	}
	recipients, err := s.groupRepo.ListMemberEmailsByGroup(ctx, n.GroupID)
	if err != nil || recipients[n.UserID].Email == "" {
		return false, err
	}
	var payload models.NotificationPayload
	if err := json.Unmarshal(n.Data, &payload); err != nil {
		return false, err
	}
	to := recipients[n.UserID]
	subject, text := emailText(to.Language, n.Title, n.Body, payload.Copy)
	return true, s.mailService.Send(to.Email, subject, text, false)
}

// pushMessage is what a phone is sent for one notification.
func pushMessage(id uuid.UUID, title, body string, payload models.NotificationPayload) string {
	data := map[string]string{
		"screen":          payload.Screen,
		"entity_type":     payload.EntityType,
		"id":              payload.ID,
		"group_id":        payload.GroupID,
		"notification_id": id.String(),
	}
	if payload.Copy != nil {
		if copyJSON, err := json.Marshal(payload.Copy); err == nil {
			data["copy"] = string(copyJSON)
		}
	}
	message, _ := json.Marshal(map[string]any{"title": title, "body": body, "data": data})
	return string(message)
}

func (s *NotificationService) persistNotificationRows(ctx context.Context, rows []models.Notification, dedupeKey string) error {
	if dedupeKey == "" {
		return s.notificationRepo.CreateNotificationsBatch(ctx, rows)
	}
	idempotent, ok := s.notificationRepo.(interface {
		CreateNotificationsBatchIdempotent(context.Context, []models.Notification) error
	})
	if !ok {
		// Keep lightweight/test implementations compatible; production uses the
		// repository implementation above and therefore gets database idempotency.
		return s.notificationRepo.CreateNotificationsBatch(ctx, rows)
	}
	return idempotent.CreateNotificationsBatchIdempotent(ctx, rows)
}

// sendToUser pushes to one person and says how many devices took it. A push
// service that cannot tell counts a send without error as one.
func (s *NotificationService) sendToUser(userID uuid.UUID, payload string) (int, error) {
	if reach, ok := s.pushService.(interface {
		SendToUserReach(uuid.UUID, string) (int, error)
	}); ok {
		return reach.SendToUserReach(userID, payload)
	}
	if err := s.pushService.SendToUser(userID, payload); err != nil {
		return 0, err
	}
	return 1, nil
}

func canonicalizePushTargetIDs(targets []notificationTarget, rows []models.Notification) {
	ids := make(map[uuid.UUID]uuid.UUID, len(rows))
	for _, row := range rows {
		ids[row.UserID] = row.ID
	}
	for i := range targets {
		if id, ok := ids[targets[i].userID]; ok {
			targets[i].notificationID = id
		}
	}
}

func (s *NotificationService) logDispatchFailure(err error, groupID uuid.UUID, nType, operation string) {
	if s.log == nil {
		return
	}
	s.log.Error().Err(err).
		Str("group_id", groupID.String()).
		Str("notification_type", nType).
		Str("operation", operation).
		Msg("notification dispatch failed")
}

// withDevices leaves out the people no push can reach, asked for all of them
// at once: one change in a household of two hundred otherwise asked the
// database four hundred times for devices that mostly are not there.
func (s *NotificationService) withDevices(targets []notificationTarget) []notificationTarget {
	devices, ok := s.pushService.(interface {
		HaveDevices(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID]bool, error)
	})
	if !ok || len(targets) < 2 {
		return targets
	}
	ids := make([]uuid.UUID, len(targets))
	for i, target := range targets {
		ids[i] = target.userID
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	have, err := devices.HaveDevices(ctx, ids)
	if err != nil {
		return targets // each is asked for on its own, as for one person
	}
	var reachable []notificationTarget
	for _, target := range targets {
		if have[target.userID] {
			reachable = append(reachable, target)
		}
	}
	return reachable
}

func (s *NotificationService) deliverPushAsync(targets []notificationTarget, title, body string, groupID uuid.UUID, nType string) {
	if s.pushService == nil || len(targets) == 0 {
		return
	}
	deliveries := append([]notificationTarget(nil), targets...)
	safego.Go("push notification", func() {
		_ = s.deliverPush(deliveries, title, body, groupID, nType)
	})
}

func (s *NotificationService) deliverPush(targets []notificationTarget, title, body string, groupID uuid.UUID, nType string) error {
	if s.pushService == nil || len(targets) == 0 {
		return nil
	}
	targets = s.withDevices(targets)
	var deliveryErrors []error
	reached := 0
	for _, target := range targets {
		devices, err := s.sendToUser(target.userID, pushMessage(target.notificationID, title, body, target.payload))
		reached += devices
		if err != nil {
			deliveryErrors = append(deliveryErrors, fmt.Errorf("user %s: %w", target.userID, err))
			if s.log != nil {
				s.log.Error().Err(err).
					Str("user_id", target.userID.String()).
					Str("notification_id", target.notificationID.String()).
					Str("group_id", groupID.String()).
					Str("notification_type", nType).
					Msg("notification push delivery failed")
			}
		}
	}
	// Reached someone: delivered. One person's phone that never takes a push
	// must not have it sent again to everyone; only a send that reached
	// nobody (the push service down) is worth trying again. Someone with no
	// device was neither reached nor failed.
	if reached > 0 || len(deliveryErrors) == 0 {
		return nil
	}
	return fmt.Errorf("%w: %w", models.ErrPushUndelivered, errors.Join(deliveryErrors...))
}

func (s *NotificationService) deliverEmailAsync(targets []notificationTarget, groupID uuid.UUID, title, body string, nType string) {
	if s.mailService == nil || len(targets) == 0 {
		return
	}
	safego.Go("notification email", func() {
		emailCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		recipients, err := s.groupRepo.ListMemberEmailsByGroup(emailCtx, groupID)
		if err != nil {
			if s.log != nil {
				s.log.Error().Err(err).
					Str("group_id", groupID.String()).
					Str("notification_type", nType).
					Msg("notification email recipient lookup failed")
			}
			return
		}
		for _, target := range targets {
			recipient := recipients[target.userID]
			if recipient.Email == "" {
				continue
			}
			subject, text := emailText(recipient.Language, title, body, target.payload.Copy)
			err := s.mailService.Send(recipient.Email, subject, text, false)
			watch.CountMail("notification", err)
			if err != nil && s.log != nil {
				s.log.Error().Err(err).
					Str("user_id", target.userID.String()).
					Str("group_id", groupID.String()).
					Str("notification_type", nType).
					Msg("notification email delivery failed")
			}
		}
	})
}

// emailText writes a notification email in the recipient's app language, as
// their phone and inbox show it. No language on record keeps the text the
// server wrote.
func emailText(language, title, body string, sentCopy *models.NotificationCopy) (string, string) {
	if sentCopy == nil {
		return title, body
	}
	if localTitle, localBody, ok := notifcopy.Render(language, *sentCopy); ok {
		return localTitle, localBody
	}
	return title, body
}

// preferenceForType maps a notification type to the corresponding preference flag.
func preferenceForType(pref *models.NotificationPreference, nType string) bool {
	switch nType {
	case models.NotificationTypeChoreDue:
		return pref.ChoreDue
	case models.NotificationTypeChoreDueDayOf:
		return pref.ChoreDueDayOf
	case models.NotificationTypeListItemAdded, models.NotificationTypeListItemsAddedDigest:
		return pref.ListItemAdded
	case models.NotificationTypeExpenseCreated,
		models.NotificationTypeRecurringExpenseCreated,
		models.NotificationTypeRecurringExpensePaused,
		models.NotificationTypeSettlementRequested,
		models.NotificationTypeSettlementConfirmed,
		models.NotificationTypeSettlementDeclined,
		models.NotificationTypeStayEnding:
		return pref.ExpenseCreated
	case models.NotificationTypeMealPlanChanged:
		return pref.MealPlanChanged
	case models.NotificationTypeWeeklyDigest:
		return pref.WeeklyDigest
	case models.NotificationTypePinwallReminder, models.NotificationTypeListReminder:
		// One "reminders" toggle covers both pinwall and list reminders.
		return pref.PinwallReminder
	default:
		return true
	}
}

// CreateNotification creates a notification and triggers push if enabled.
func (s *NotificationService) CreateNotification(ctx context.Context, n *models.Notification) error {
	if n.ID == uuid.Nil {
		n.ID = uuid.New()
	}
	n.CreatedAt = time.Now().UTC()
	n.IsRead = false

	if err := s.notificationRepo.CreateNotification(ctx, n); err != nil {
		s.logDispatchFailure(err, n.GroupID, n.Type, "persist notification inbox row")
		return fmt.Errorf("create notification: %w", err)
	}

	// Trigger push if enabled for this notification type.
	// When GroupID is provided, we look up the user's preference for that group.
	// Push delivery requires Firebase/APNS setup (Slice 7 placeholder).
	if n.GroupID != uuid.Nil && s.pushService != nil {
		pref, err := s.notificationRepo.GetPreference(ctx, n.UserID, n.GroupID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				pref = models.DefaultNotificationPreference(n.UserID, n.GroupID)
			} else {
				if s.log != nil {
					s.log.Error().Err(err).
						Str("user_id", n.UserID.String()).
						Str("group_id", n.GroupID.String()).
						Msg("notification preference lookup failed; push suppressed")
				}
				return nil
			}
		}
		if !pref.PushEnabled || !preferenceForType(pref, n.Type) {
			return nil
		}
		payloadMap := map[string]interface{}{
			"title": n.Title,
			"body":  n.Body,
		}
		if len(n.Data) > 0 {
			var dataMap map[string]interface{}
			if err := json.Unmarshal(n.Data, &dataMap); err == nil {
				dataMap["notification_id"] = n.ID.String()
				payloadMap["data"] = dataMap
			}
		} else {
			payloadMap["data"] = map[string]string{"notification_id": n.ID.String()}
		}
		payloadBytes, _ := json.Marshal(payloadMap)
		if err := s.pushService.SendToUser(n.UserID, string(payloadBytes)); err != nil && s.log != nil {
			s.log.Error().Err(err).
				Str("user_id", n.UserID.String()).
				Str("group_id", n.GroupID.String()).
				Str("notification_type", n.Type).
				Msg("notification push delivery failed")
		}
	}

	return nil
}

// GetNotification retrieves a notification by ID, enforcing ownership.
func (s *NotificationService) GetNotification(ctx context.Context, userID, notificationID uuid.UUID) (*models.Notification, error) {
	n, err := s.notificationRepo.GetNotificationByID(ctx, notificationID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "notification", ID: notificationID.String()}
		}
		return nil, fmt.Errorf("get notification: %w", err)
	}
	if n.UserID != userID {
		return nil, &api.PermissionDeniedError{Action: "access notification"}
	}
	return n, nil
}

// ListNotifications lists notifications for a user.
func (s *NotificationService) ListNotifications(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Notification, error) {
	return s.notificationRepo.ListNotificationsByUser(ctx, userID, limit, offset)
}

// ListNotificationsForGroups lists only notifications belonging to the
// supplied household allow-list. It is used by long-lived integration
// credentials, whose owning user may belong to additional households.
func (s *NotificationService) ListNotificationsForGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, limit, offset int) ([]models.Notification, error) {
	return s.notificationRepo.ListNotificationsByUserAndGroups(ctx, userID, groupIDs, limit, offset)
}

// ListNotificationsBefore lists an older page using a stable cursor.
func (s *NotificationService) ListNotificationsBefore(ctx context.Context, userID uuid.UUID, before time.Time, beforeID uuid.UUID, limit int) ([]models.Notification, error) {
	return s.notificationRepo.ListNotificationsByUserBefore(ctx, userID, before, beforeID, limit)
}

// ListNotificationsBeforeForGroups is the scoped keyset-pagination variant.
func (s *NotificationService) ListNotificationsBeforeForGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, before time.Time, beforeID uuid.UUID, limit int) ([]models.Notification, error) {
	return s.notificationRepo.ListNotificationsByUserAndGroupsBefore(ctx, userID, groupIDs, before, beforeID, limit)
}

// CountUnreadNotifications returns the user's unread inbox count.
func (s *NotificationService) CountUnreadNotifications(ctx context.Context, userID uuid.UUID) (int, error) {
	return s.notificationRepo.CountUnreadNotifications(ctx, userID)
}

// CountUnreadNotificationsForGroups counts unread rows inside an integration
// credential's household allow-list.
func (s *NotificationService) CountUnreadNotificationsForGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID) (int, error) {
	return s.notificationRepo.CountUnreadNotificationsByGroups(ctx, userID, groupIDs)
}

// MarkAsRead marks a single notification as read.
func (s *NotificationService) MarkAsRead(ctx context.Context, userID, notificationID uuid.UUID) error {
	n, err := s.notificationRepo.GetNotificationByID(ctx, notificationID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "notification", ID: notificationID.String()}
		}
		return fmt.Errorf("get notification: %w", err)
	}
	if n.UserID != userID {
		return &api.PermissionDeniedError{Action: "mark notification as read"}
	}
	return s.notificationRepo.MarkAsRead(ctx, notificationID)
}

// MarkAllAsRead marks the user's notifications read. A non-nil before limits
// it to those created by then: the app queues a read-all and may send it much
// later, and what arrived in between has not been seen.
func (s *NotificationService) MarkAllAsRead(ctx context.Context, userID uuid.UUID, before *time.Time) error {
	return s.notificationRepo.MarkAllAsRead(ctx, userID, before)
}

// MarkAllAsReadForGroups marks only notifications inside the supplied
// household allow-list, limited by before as for MarkAllAsRead.
func (s *NotificationService) MarkAllAsReadForGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, before *time.Time) error {
	return s.notificationRepo.MarkAllAsReadByGroups(ctx, userID, groupIDs, before)
}

// DeleteNotification deletes a notification.
func (s *NotificationService) DeleteNotification(ctx context.Context, userID, notificationID uuid.UUID) error {
	n, err := s.notificationRepo.GetNotificationByID(ctx, notificationID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "notification", ID: notificationID.String()}
		}
		return fmt.Errorf("get notification: %w", err)
	}
	if n.UserID != userID {
		return &api.PermissionDeniedError{Action: "delete notification"}
	}
	return s.notificationRepo.DeleteNotification(ctx, notificationID)
}

// GetPreferences retrieves notification preferences for a user across all groups.
func (s *NotificationService) GetPreferences(ctx context.Context, userID uuid.UUID) ([]models.NotificationPreference, error) {
	prefs, err := s.notificationRepo.GetPreferencesByUser(ctx, userID)
	if err != nil {
		return nil, err
	}
	groups, err := s.groupRepo.ListGroupsByUser(ctx, userID, 500, 0)
	if err != nil {
		return nil, fmt.Errorf("list preference groups: %w", err)
	}
	byGroup := make(map[uuid.UUID]models.NotificationPreference, len(prefs))
	for _, pref := range prefs {
		byGroup[pref.GroupID] = pref
	}
	result := make([]models.NotificationPreference, 0, len(groups))
	for _, group := range groups {
		if pref, ok := byGroup[group.ID]; ok {
			result = append(result, pref)
		} else {
			result = append(result, *models.DefaultNotificationPreference(userID, group.ID))
		}
	}
	return result, nil
}

// GetPreferencesForGroups returns preferences only for allowed households.
// Filtering after canonical preference/default construction keeps behavior
// identical to the interactive client without exposing other group records.
func (s *NotificationService) GetPreferencesForGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID) ([]models.NotificationPreference, error) {
	prefs, err := s.GetPreferences(ctx, userID)
	if err != nil {
		return nil, err
	}
	allowed := make(map[uuid.UUID]struct{}, len(groupIDs))
	for _, groupID := range groupIDs {
		allowed[groupID] = struct{}{}
	}
	result := make([]models.NotificationPreference, 0, len(groupIDs))
	for _, pref := range prefs {
		if _, ok := allowed[pref.GroupID]; ok {
			result = append(result, pref)
		}
	}
	return result, nil
}

// GetGroupPreference retrieves notification preferences for a user in a specific group.
func (s *NotificationService) GetGroupPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	if err := requireGroupMember(ctx, s.groupRepo, groupID, userID); err != nil {
		return nil, err
	}
	pref, err := s.notificationRepo.GetPreference(ctx, userID, groupID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// Return defaults
			return models.DefaultNotificationPreference(userID, groupID), nil
		}
		return nil, fmt.Errorf("get preference: %w", err)
	}
	return pref, nil
}

// UpdatePreferences upserts notification preferences for a user/group.
func (s *NotificationService) UpdatePreferences(ctx context.Context, userID uuid.UUID, pref *models.NotificationPreference, changed ...string) error {
	if pref.UserID != uuid.Nil && pref.UserID != userID {
		return &api.PermissionDeniedError{Action: "update notification preference"}
	}
	pref.UserID = userID
	if err := requireGroupMember(ctx, s.groupRepo, pref.GroupID, userID); err != nil {
		return err
	}
	return s.notificationRepo.UpsertPreference(ctx, pref, changed...)
}

// WeeklyDigest aggregates household activity for the past week.
// Delivery via email/push requires external provider setup.
func (s *NotificationService) WeeklyDigest(ctx context.Context, groupID uuid.UUID) (map[string]interface{}, error) {
	counts, err := s.activityRepo.CountWeeklyActivity(ctx, groupID)
	if err != nil {
		return nil, fmt.Errorf("weekly digest: %w", err)
	}
	return map[string]interface{}{
		"group_id":   groupID,
		"period":     "last_7_days",
		"chores":     counts["chores"],
		"expenses":   counts["expenses"],
		"lists":      counts["lists"],
		"meal_plans": counts["meal_plans"],
		"recipes":    counts["recipes"],
	}, nil
}
