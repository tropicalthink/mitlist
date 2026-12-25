package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// An expense notifies the people in it, not the whole household: in a
// 120-person hall every expense reached all 119 others, about 30
// notifications a person a week for money they had no part in. A burst of
// expenses still arrives as one notification, to everyone in any of them.
func TestExpenseNotification_ReachesOnlyThePeopleInIt(t *testing.T) {
	h := newChurnHouse(t, "ana", "ben", "cai", "dev")
	router, cnt := scaleRouter(t, &scaleTracer{})
	h.router = router

	h.expense("ana", 3000, "ana", "ben")
	h.expense("ana", 2000, "ana", "cai")
	newsSaved(t)
	_, err := testDB.Exec(context.Background(), "UPDATE activity_notification_batches SET deliver_after = now() - interval '1 second'")
	require.NoError(t, err)
	// Daytime: a digest due at night waits for the household's morning.
	jobs.NewActivityNotificationDigest(testDB, cnt.NotificationService(), logger.New("test")).RunAt(noonTomorrow())

	got := map[string]int{}
	for _, name := range []string{"ana", "ben", "cai", "dev"} {
		var inbox []models.Notification
		parseJSONResponse(t, h.ok("GET", "/notifications?limit=50&offset=0", nil, name), &inbox)
		for _, n := range inbox {
			if n.Type == models.NotificationTypeExpenseCreated {
				got[name]++
			}
		}
	}
	require.Equal(t, map[string]int{"ben": 1, "cai": 1}, got)
}

// noonTomorrow is a time no household is quiet at: tomorrow's noon, UTC.
func noonTomorrow() time.Time {
	t := time.Now().UTC().AddDate(0, 0, 1)
	return time.Date(t.Year(), t.Month(), t.Day(), 12, 0, 0, 0, time.UTC)
}
