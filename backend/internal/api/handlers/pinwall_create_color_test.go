package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// The app picks a note's colour as it is pinned and sends it, so the note has
// the same one for everybody and keeps it as it syncs. A colour this server
// does not know is left out; the note is never refused over it.
func TestPinwallCreate_KeepsTheNotesColor(t *testing.T) {
	f := newPinwallLinkFixture(t)
	mint := "mint"
	for sent, want := range map[string]*string{mint: &mint, "octarine": nil, "": nil} {
		created := f.create(t, map[string]any{"content": "WiFi code", "color": sent})
		stored, err := f.pinRepo.GetPostByID(context.Background(), uuid.MustParse(created.ID))
		require.NoError(t, err)
		require.Equal(t, want, stored.Color, sent)
	}
}
