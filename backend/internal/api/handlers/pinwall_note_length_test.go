package handlers

import (
	"net/http"
	"strings"
	"testing"
)

// The app lets a note hold 2000 characters; the server counted bytes, so a
// note of 1001 "ä" (2 bytes each) was refused after the composer had cleared
// and the note was lost. The limit is characters on both sides.
func TestPinwallNote_LimitCountsCharactersNotBytes(t *testing.T) {
	f := newPinwallLinkFixture(t)
	umlauts := strings.Repeat("ä", 1500)
	created := f.create(t, map[string]any{"content": umlauts})

	rec := execRequest(t, f.router, "PUT", "/pinwall/posts/"+created.ID,
		map[string]any{"group_id": f.group.ID.String(), "content": strings.Repeat("ö", 2000)}, f.token)
	requireStatus(t, rec, http.StatusOK)

	rec = execRequest(t, f.router, "POST", "/pinwall/posts",
		map[string]any{"group_id": f.group.ID.String(), "content": strings.Repeat("ä", 2001)}, f.token)
	requireStatus(t, rec, http.StatusBadRequest)
}
