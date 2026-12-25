package services

import (
	"context"
	"errors"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// countingPush knows who has a phone and counts who was asked for one by one.
type countingPush struct {
	PushService
	devices map[uuid.UUID]bool
	fails   error
	asked   int
	sent    []uuid.UUID
}

func (p *countingPush) HaveDevices(_ context.Context, ids []uuid.UUID) (map[uuid.UUID]bool, error) {
	p.asked++
	return p.devices, p.fails
}

func (p *countingPush) SendToUser(id uuid.UUID, _ string) error {
	p.sent = append(p.sent, id)
	return nil
}

// One change in a big household looks for everyone's devices once, not once
// for each housemate, and still reaches everyone who has one.
func TestAPushToManyLooksForDevicesOnce(t *testing.T) {
	var targets []notificationPushTarget
	for range 200 {
		targets = append(targets, notificationPushTarget{userID: uuid.New(), notificationID: uuid.New()})
	}
	phones := map[uuid.UUID]bool{targets[3].userID: true, targets[150].userID: true}
	push := &countingPush{devices: phones}
	s := &NotificationService{pushService: push}
	require.NoError(t, s.deliverPush(targets, "t", "b", models.NotificationPayload{}, uuid.New(), "list"))
	assert.Equal(t, 1, push.asked)
	assert.Equal(t, []uuid.UUID{targets[3].userID, targets[150].userID}, push.sent)

	// Not knowing is no reason to leave someone out.
	push = &countingPush{fails: errors.New("the database is away")}
	s.pushService = push
	require.NoError(t, s.deliverPush(targets, "t", "b", models.NotificationPayload{}, uuid.New(), "list"))
	assert.Len(t, push.sent, 200)
}
