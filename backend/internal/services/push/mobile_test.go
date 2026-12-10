package push

import (
	"context"
	"errors"
	"fmt"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// fakeMobile answers each device token with the error in failures.
type fakeMobile struct {
	failures      map[string]error
	notifications []string
	refreshes     []string
}

func (f *fakeMobile) SendNotification(_ context.Context, device models.DeviceToken, _ string) error {
	f.notifications = append(f.notifications, device.Token)
	return f.failures[device.Token]
}

func (f *fakeMobile) SendWidgetRefresh(_ context.Context, device models.DeviceToken, _ uuid.UUID) error {
	f.refreshes = append(f.refreshes, device.Token)
	return f.failures[device.Token]
}

func twoDevices(userID uuid.UUID) (models.DeviceToken, models.DeviceToken) {
	return models.DeviceToken{ID: uuid.New(), UserID: userID, Platform: "android", Token: "gone-token"},
		models.DeviceToken{ID: uuid.New(), UserID: userID, Platform: "ios", Token: "flaky-token"}
}

// A device the provider no longer knows is forgotten; one that failed for
// another reason is kept.
func TestSendToUser_ForgetsOnlyUnregisteredDevices(t *testing.T) {
	userID := uuid.New()
	gone, flaky := twoDevices(userID)
	repo := &stubAuthRepo{devices: []models.DeviceToken{gone, flaky}}
	mobile := &fakeMobile{failures: map[string]error{
		gone.Token:  fmt.Errorf("relay: %w", ErrDeviceUnregistered),
		flaky.Token: errors.New("relay: HTTP 502"),
	}}
	svc := newTestService(t, repo, &stubHTTPClient{status: 201})
	svc.mobile = mobile

	err := svc.SendToUser(userID, `{"title":"hi","body":"there"}`)

	require.Error(t, err, "no device took the notification")
	require.ElementsMatch(t, []string{gone.Token, flaky.Token}, mobile.notifications)
	require.Equal(t, []uuid.UUID{gone.ID}, repo.deletedTokens)
}

func TestSendWidgetRefresh_ForgetsOnlyUnregisteredDevices(t *testing.T) {
	userID := uuid.New()
	gone, flaky := twoDevices(userID)
	repo := &stubAuthRepo{devices: []models.DeviceToken{gone, flaky}}
	mobile := &fakeMobile{failures: map[string]error{
		gone.Token:  &permanentFCMError{status: 404},
		flaky.Token: &transientFCMError{status: 503},
	}}
	svc := newTestService(t, repo, &stubHTTPClient{status: 201})
	svc.mobile = mobile

	svc.SendWidgetRefresh(context.Background(), []uuid.UUID{userID}, uuid.New())

	require.ElementsMatch(t, []string{gone.Token, flaky.Token}, mobile.refreshes)
	require.Equal(t, []uuid.UUID{gone.ID}, repo.deletedTokens)
}

// Without a mobile sender only web push goes out, and device rows are not
// even read.
func TestSendToUser_NoMobileSender(t *testing.T) {
	userID := uuid.New()
	gone, _ := twoDevices(userID)
	repo := &stubAuthRepo{devices: []models.DeviceToken{gone}}
	svc := newTestService(t, repo, &stubHTTPClient{status: 201})

	require.NoError(t, svc.SendToUser(userID, `{"title":"hi"}`))
	require.Empty(t, repo.deletedTokens)
}

func TestCollapseKey(t *testing.T) {
	require.Equal(t, "chore:11111111-1111-1111-1111-111111111111",
		CollapseKey(`{"title":"t","data":{"entity_type":"chore","id":"11111111-1111-1111-1111-111111111111"}}`))
	require.Equal(t, "", CollapseKey(`{"title":"t","data":{"notification_id":"x"}}`))
	require.Equal(t, "", CollapseKey("not json"))
}
