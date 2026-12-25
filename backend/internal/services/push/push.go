package push

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"time"

	webpush "github.com/SherClockHolmes/webpush-go"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/security"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// notifPrefRepo is the minimal repo interface needed to check opt-out preferences.
type notifPrefRepo interface {
	GetPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error)
	GetPreferencesByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]*models.NotificationPreference, error)
}

// Service provides push notification operations.
type Service struct {
	cfg       *config.Config
	log       *logger.Logger
	authRepo  repositories.AuthRepo
	groupRepo repositories.GroupRepo
	notifRepo notifPrefRepo

	// mobile delivers to Android and iOS devices: FCM with this server's own
	// credentials, or the push relay. Nil when neither is configured.
	mobile        MobileSender
	webpushClient webpush.HTTPClient
}

// New creates a new push notification service. mobile may be nil: then only
// web push is sent.
func New(cfg *config.Config, log *logger.Logger, authRepo repositories.AuthRepo, groupRepo repositories.GroupRepo, notifRepo notifPrefRepo, mobile MobileSender) *Service {
	return &Service{
		cfg:           cfg,
		log:           log,
		authRepo:      authRepo,
		groupRepo:     groupRepo,
		notifRepo:     notifRepo,
		mobile:        mobile,
		webpushClient: security.NewPublicClient(10 * time.Second),
	}
}

// SendToUser sends a push notification to all subscriptions/devices for a user.
func (s *Service) SendToUser(userID uuid.UUID, payload string) error {
	_, err := s.SendToUserReach(userID, payload)
	return err
}

// SendToUserReach is SendToUser that also says how many of the person's
// devices took it: 0 with no error means they have none.
func (s *Service) SendToUserReach(userID uuid.UUID, payload string) (int, error) {
	ctx := context.Background()
	var deliveryErrors []error
	delivered := 0

	// Web push (VAPID)
	subs, err := s.authRepo.ListPushSubscriptionsByUser(ctx, userID)
	if err != nil {
		s.log.Error().Err(err).Str("user_id", userID.String()).Msg("failed to list push subscriptions")
		return 0, err
	}
	for _, sub := range subs {
		switch err := s.sendWebPush(ctx, sub, payload); {
		case errors.Is(err, errSubscriptionGone):
			// A browser the person no longer has: not reached, not a failure.
		case err != nil:
			deliveryErrors = append(deliveryErrors, err)
		default:
			delivered++
		}
	}

	// Mobile (FCM directly or through the push relay)
	if s.mobile != nil {
		tokens, err := s.authRepo.ListDeviceTokensByUser(ctx, userID)
		if err != nil {
			s.log.Error().Err(err).Str("user_id", userID.String()).Msg("failed to list device tokens")
			deliveryErrors = append(deliveryErrors, err)
		} else {
			for _, dt := range tokens {
				if err := s.mobile.SendNotification(ctx, dt, payload); err != nil {
					deliveryErrors = append(deliveryErrors, err)
					s.mobileFailed(ctx, userID, dt, err, "mobile push failed")
				} else {
					delivered++
				}
			}
		}
	}

	if delivered > 0 {
		watch.Tried(watch.GatePush, userID.String(), true)
		watch.Count("push", "accepted")
		return delivered, nil
	}
	if len(deliveryErrors) == 0 {
		return 0, nil
	}
	if !allUnregistered(deliveryErrors) {
		watch.Tried(watch.GatePush, userID.String(), false)
		watch.Count("push", "failed")
	}
	return 0, errors.Join(deliveryErrors...)
}

// HaveDevices says which of userIDs have a browser or phone a push can go to.
func (s *Service) HaveDevices(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID]bool, error) {
	have := map[uuid.UUID]bool{}
	browsers, err := s.authRepo.ListPushSubscriptionsByUserIDs(ctx, userIDs)
	if err != nil {
		return nil, err
	}
	for id := range browsers {
		have[id] = true
	}
	if s.mobile == nil {
		return have, nil
	}
	phones, err := s.authRepo.ListDeviceTokensByUserIDs(ctx, userIDs)
	if err != nil {
		return nil, err
	}
	for id := range phones {
		have[id] = true
	}
	return have, nil
}

// allUnregistered: every device tried is an install that is gone.
func allUnregistered(errs []error) bool {
	for _, err := range errs {
		if !errors.Is(err, ErrDeviceUnregistered) {
			return false
		}
	}
	return true
}

// BroadcastToGroup broadcasts a push notification to all members of a group.
func (s *Service) BroadcastToGroup(groupID uuid.UUID, payload string) error {
	return s.broadcastExcluding(groupID, uuid.Nil, payload)
}

// BroadcastToGroupExcluding broadcasts to all group members except excludeUserID.
// Pass uuid.Nil as excludeUserID to broadcast to everyone.
func (s *Service) BroadcastToGroupExcluding(groupID, excludeUserID uuid.UUID, payload string) error {
	return s.broadcastExcluding(groupID, excludeUserID, payload)
}

func (s *Service) broadcastExcluding(groupID, excludeUserID uuid.UUID, payload string) error {
	ctx := context.Background()
	members, err := s.groupRepo.ListMembershipsByGroup(ctx, groupID)
	if err != nil {
		s.log.Error().Err(err).Str("group_id", groupID.String()).Msg("broadcast: failed to list group members")
		return err
	}

	var prefs map[uuid.UUID]*models.NotificationPreference
	if s.notifRepo != nil {
		prefs, err = s.notifRepo.GetPreferencesByGroup(ctx, groupID)
		if err != nil {
			s.log.Warn().Err(err).Str("group_id", groupID.String()).Msg("broadcast: failed to load preferences")
		}
	}

	targetUserIDs := make([]uuid.UUID, 0, len(members))
	for _, m := range members {
		if m.UserID == excludeUserID {
			continue
		}
		if prefs != nil {
			if pref, ok := prefs[m.UserID]; ok && !pref.PushEnabled {
				continue
			}
		}
		targetUserIDs = append(targetUserIDs, m.UserID)
	}
	if len(targetUserIDs) == 0 {
		return nil
	}

	subsByUser, err := s.authRepo.ListPushSubscriptionsByUserIDs(ctx, targetUserIDs)
	if err != nil {
		s.log.Error().Err(err).Msg("broadcast: failed to list push subscriptions")
		return err
	}

	var tokensByUser map[uuid.UUID][]models.DeviceToken
	if s.mobile != nil {
		tokensByUser, err = s.authRepo.ListDeviceTokensByUserIDs(ctx, targetUserIDs)
		if err != nil {
			s.log.Error().Err(err).Msg("broadcast: failed to list device tokens")
		}
	}

	for _, userID := range targetUserIDs {
		for _, sub := range subsByUser[userID] {
			if err := s.sendWebPush(ctx, sub, payload); err != nil && !errors.Is(err, errSubscriptionGone) {
				s.log.Warn().Err(err).Str("user_id", userID.String()).Msg("web push delivery failed")
			}
		}
		for _, dt := range tokensByUser[userID] {
			if err := s.mobile.SendNotification(ctx, dt, payload); err != nil {
				s.mobileFailed(ctx, userID, dt, err, "mobile push failed")
			}
		}
	}
	return nil
}

// errSubscriptionGone: the push service said the subscription no longer
// exists (404/410); it has been deleted.
var errSubscriptionGone = errors.New("push subscription gone")

// withLanguage adds the owner's app language to a payload's data, for the web
// app's service worker, which writes the words itself and otherwise knows
// only the browser's language.
func withLanguage(payload, language string) string {
	if language == "" {
		return payload
	}
	var message map[string]json.RawMessage
	if json.Unmarshal([]byte(payload), &message) != nil {
		return payload
	}
	data := map[string]json.RawMessage{}
	if raw, ok := message["data"]; ok && json.Unmarshal(raw, &data) != nil || data == nil {
		return payload
	}
	data["language"], _ = json.Marshal(language)
	message["data"], _ = json.Marshal(data)
	out, err := json.Marshal(message)
	if err != nil {
		return payload
	}
	return string(out)
}

// sendWebPush sends a single web-push notification and prunes the subscription on 404/410.
func (s *Service) sendWebPush(ctx context.Context, sub models.PushSubscription, payload string) error {
	if err := ValidatePushEndpoint(sub.Endpoint); err != nil {
		s.log.Warn().Err(err).Str("sub_id", sub.ID.String()).Msg("web push endpoint failed send-time validation")
		return err
	}
	payload = withLanguage(payload, sub.Language)
	for attempt := 0; attempt < 2; attempt++ {
		resp, err := webpush.SendNotificationWithContext(
			ctx,
			[]byte(payload),
			&webpush.Subscription{
				Endpoint: sub.Endpoint,
				Keys: webpush.Keys{
					P256dh: sub.P256dh,
					Auth:   sub.Auth,
				},
			},
			&webpush.Options{
				Subscriber:      s.cfg.VapidSubject,
				VAPIDPublicKey:  s.cfg.VapidPublicKey,
				VAPIDPrivateKey: s.cfg.VapidPrivateKey,
				TTL:             86400,
				HTTPClient:      s.webpushClient,
			},
		)
		if err != nil {
			watch.Note(watch.PushWeb, err)
			s.log.Warn().Err(err).Str("sub_id", sub.ID.String()).Msg("web push failed")
			if resp != nil {
				_ = resp.Body.Close()
			}
			return fmt.Errorf("web push %s: %w", sub.ID, err)
		}
		status := resp.StatusCode
		_ = resp.Body.Close()
		if (status == http.StatusTooManyRequests || status >= 500) && attempt == 0 {
			s.log.Warn().Int("status", status).Str("sub_id", sub.ID.String()).Msg("web push transient failure; retrying")
			continue
		}
		if status == http.StatusNotFound || status == http.StatusGone {
			if delErr := s.authRepo.DeletePushSubscription(ctx, sub.ID); delErr != nil {
				s.log.Warn().Err(delErr).Str("sub_id", sub.ID.String()).Msg("failed to prune dead push subscription")
			} else {
				s.log.Info().Str("sub_id", sub.ID.String()).Msg("pruned expired push subscription")
			}
			watch.Note(watch.PushWeb, nil)
			return errSubscriptionGone
		}
		if status >= 400 {
			kind := watch.HTTPKind(status)
			if status == http.StatusBadRequest || status == http.StatusRequestEntityTooLarge {
				kind = watch.Recipient // this browser, or this one message
			}
			watch.Note(watch.PushWeb, watch.As(kind, fmt.Errorf("HTTP %d", status)))
			s.log.Warn().Int("status", status).Str("sub_id", sub.ID.String()).Msg("web push non-2xx")
			return fmt.Errorf("web push %s returned HTTP %d", sub.ID, status)
		}
		watch.Note(watch.PushWeb, nil)
		return nil
	}
	return fmt.Errorf("web push %s exhausted retries", sub.ID)
}

// mobileFailed logs a failed mobile delivery and forgets a device token the
// provider no longer knows.
func (s *Service) mobileFailed(ctx context.Context, userID uuid.UUID, dt models.DeviceToken, err error, msg string) {
	s.log.Warn().Err(err).Str("user_id", userID.String()).Str("token", dt.Token[:min(8, len(dt.Token))]).Msg(msg)
	if !errors.Is(err, ErrDeviceUnregistered) {
		return
	}
	if delErr := s.authRepo.DeleteDeviceToken(ctx, userID, dt.ID); delErr != nil {
		s.log.Warn().Err(delErr).Str("token_id", dt.ID.String()).Msg("failed to prune invalid device token")
	}
}

func min(a, b int) int {
	if a < b {
		return a
	}
	return b
}
