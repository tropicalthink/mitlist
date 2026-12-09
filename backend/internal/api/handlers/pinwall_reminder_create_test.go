package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// A note pinned offline with a reminder reaches the server when it is back
// online, possibly after the reminder time (or from a phone whose clock runs
// behind). The note is kept and its reminder goes out at once, instead of the
// whole note being refused and lost in the outbox.
func TestPinwallCreate_KeepsANoteWhoseReminderPassedWhileQueued(t *testing.T) {
	f := newPinwallLinkFixture(t)
	passed := time.Now().UTC().Add(-20 * time.Minute).Truncate(time.Second)
	created := f.create(t, map[string]any{"content": "bins out", "remind_at": passed.Format(time.RFC3339)})

	stored, err := f.pinRepo.GetPostByID(context.Background(), uuid.MustParse(created.ID))
	require.NoError(t, err)
	require.NotNil(t, stored.RemindAt)
	require.True(t, stored.RemindAt.Equal(passed))
	require.Nil(t, stored.ReminderSentAt, "the reminder is still due, so the job sends it")
}
