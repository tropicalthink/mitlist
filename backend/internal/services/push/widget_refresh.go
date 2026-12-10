package push

import (
	"context"

	"github.com/google/uuid"
)

// WidgetRefreshType is the data "type" of the silent push that tells a
// device to refresh its home screen widgets (plans/047, contract C6).
const WidgetRefreshType = "widget_refresh"

// widgetRefreshMessage is data-only: no notification block, so neither
// platform shows anything. Android gets it at normal priority; iOS as a
// background push, which Apple throttles to a few an hour per app.
func widgetRefreshMessage(deviceToken string, groupID uuid.UUID) FCMMessage {
	collapse := "widgets:" + groupID.String()
	var msg FCMMessage
	msg.Message.Token = deviceToken
	msg.Message.Data = map[string]string{"type": WidgetRefreshType, "group_id": groupID.String()}
	msg.Message.Android = &FCMAndroidConfig{CollapseKey: collapse, Priority: "normal"}
	msg.Message.APNS = &FCMAPNSConfig{
		Headers: map[string]string{
			"apns-push-type":   "background",
			"apns-priority":    "5",
			"apns-collapse-id": collapse,
		},
		Payload: map[string]any{"aps": map[string]any{"content-available": 1}},
	}
	return msg
}

// SendWidgetRefresh sends the widget refresh push to every mobile device of
// userIDs. It is best effort: failures are logged, and a device whose token
// is no longer registered is pruned as for notifications.
func (s *Service) SendWidgetRefresh(ctx context.Context, userIDs []uuid.UUID, groupID uuid.UUID) {
	if len(userIDs) == 0 || s.mobile == nil {
		return
	}
	tokensByUser, err := s.authRepo.ListDeviceTokensByUserIDs(ctx, userIDs)
	if err != nil {
		s.log.Warn().Err(err).Str("group_id", groupID.String()).Msg("widget refresh: failed to list device tokens")
		return
	}
	for userID, tokens := range tokensByUser {
		for _, dt := range tokens {
			if err := s.mobile.SendWidgetRefresh(ctx, dt, groupID); err != nil {
				s.mobileFailed(ctx, userID, dt, err, "widget refresh push failed")
			}
		}
	}
}
