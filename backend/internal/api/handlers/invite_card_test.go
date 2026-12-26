package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// What a chat shows for an invite link: who invites to what, in the inviter's
// language, and what to do when the invite has run out. Nothing else.
func TestInviteCard(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	authed, h := newGroupRouter(t)
	public := chi.NewRouter()
	public.Route("/api/v1", h.RegisterPublicRoutes)

	owner := createTestUser(t, "card-owner@example.com", "Password123!")
	household := uuid.New()
	createGroceryTestGroup(t, owner.ID, `Haus <"am See">`)
	require.NoError(t, testDB.QueryRow(ctx, "SELECT group_id FROM group_memberships WHERE user_id = $1", owner.ID).Scan(&household))
	_, err := testDB.Exec(ctx, "UPDATE users SET language = 'de', first_name = 'Sam', last_name = 'Secret' WHERE id = $1", owner.ID)
	require.NoError(t, err)
	rec := execRequest(t, authed, "POST", "/api/v1/groups/"+household.String()+"/members", map[string]any{"role": "member"}, generateTestToken(owner.ID))
	requireStatus(t, rec, http.StatusCreated)
	var invite models.GroupInvite
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &invite))

	card := func(code string) string {
		rec := execRequest(t, public, "GET", "/api/v1/invites/"+code+"/card", nil, "")
		requireStatus(t, rec, http.StatusOK)
		require.Equal(t, "text/html; charset=utf-8", rec.Header().Get("Content-Type"))
		require.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
		return rec.Body.String()
	}

	page := card(invite.Code)
	require.Contains(t, page, `<html lang="de">`)
	require.Contains(t, page, `<meta property="og:title" content="Sam lädt dich in Haus &lt;&#34;am See&#34;&gt; ein">`)
	require.Contains(t, page, `content="`+strings.TrimRight(ShareLinkBaseURL, "/")+`/icons/Icon-512.png"`)
	for _, never := range []string{"Secret", "card-owner", household.String(), owner.ID.String()} {
		require.NotContains(t, page, never)
	}

	// A code nobody made, and the spoken one, tell nothing of a household.
	for _, code := range []string{"BOLD-MAPLE-0000000000000", *invite.SpokenCode} {
		page = card(code)
		require.Contains(t, page, "This invite has expired")
		require.NotContains(t, page, "Sam")
	}

	_, err = testDB.Exec(ctx, "UPDATE group_invites SET expires_at = now() - interval '1 hour'")
	require.NoError(t, err)
	page = card(invite.Code)
	require.Contains(t, page, "Diese Einladung ist abgelaufen")
	require.Contains(t, page, "neuen Link")
	require.NotContains(t, page, "am See")
}
