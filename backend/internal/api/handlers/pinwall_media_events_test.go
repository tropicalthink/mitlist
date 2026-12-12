package handlers

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// pinwallEvents reads the pinwall events the hub delivers to ch until it has
// been quiet for a moment.
func pinwallEvents(t *testing.T, ch chan []byte) []sse.Event {
	t.Helper()
	var got []sse.Event
	for {
		select {
		case raw := <-ch:
			var event sse.Event
			require.NoError(t, json.Unmarshal(raw, &event))
			if len(event.Type) > 8 && event.Type[:8] == "pinwall:" {
				got = append(got, event)
			}
		case <-time.After(time.Second):
			return got
		}
	}
}

// A photo added to a note, or taken off it, reaches housemates with the
// board open: they refetch the notes on pinwall:post_updated, as for an
// edit of the note's text.
func TestPinwallPhotoAddedOrRemovedTellsHousemates(t *testing.T) {
	w := newStoredFilesWorld(t)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	NewPinwallMediaHandler(w.cnt.PinwallMediaService()).RegisterRoutes(r)

	note := &models.PinwallPost{GroupID: w.group.ID, UserID: w.admin.ID, Content: "New mop is in the hall"}
	require.NoError(t, repositories.NewPinwallRepository(testDB).CreatePost(context.Background(), note))
	photo := w.storeFile(t, 100)
	postID := note.ID.String()

	events := w.cnt.SSEHub().Subscribe(w.group.ID.String(), "")
	defer w.cnt.SSEHub().Unsubscribe(w.group.ID.String(), events)

	rec := execRequest(t, r, "POST", "/pinwall/posts/"+postID+"/attachments", map[string]any{
		"group_id": w.group.ID, "attachment_id": photo.ID,
	}, w.token)
	requireStatus(t, rec, 204)
	added := pinwallEvents(t, events)

	rec = execRequest(t, r, "DELETE", "/pinwall/posts/"+postID+"/attachments/"+photo.ID.String()+"?group_id="+w.group.ID.String(), nil, w.token)
	requireStatus(t, rec, 204)
	removed := pinwallEvents(t, events)

	for name, got := range map[string][]sse.Event{"added": added, "removed": removed} {
		require.Len(t, got, 1, "photo %s: housemates were told nothing", name)
		require.Equal(t, "pinwall:post_updated", got[0].Type, name)
		require.Equal(t, w.group.ID.String(), got[0].GroupID, name)
		var payload map[string]string
		require.NoError(t, json.Unmarshal(got[0].Payload, &payload))
		require.Equal(t, postID, payload["post_id"], name)
	}
}
