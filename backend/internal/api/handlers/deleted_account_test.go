package handlers

import (
	"context"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/services"
)

// Undo for someone who deleted their account after they were removed made
// them a housemate again without a name, whom nobody could reach and every
// new split counted.
func TestRemoval_UndoAfterTheyDeletedTheirAccount(t *testing.T) {
	w := newSeniorityWorld(t)
	require.Equal(t, 204, w.remove(t, w.bobTok, w.carol).code)
	_, err := newTestUserRepo().SoftDelete(context.Background(), w.carol.ID)
	require.NoError(t, err)
	assert.Equal(t, &httpResult{code: 409, reason: "not_removed"}, strip(w.restore(t, w.bobTok, w.carol)))
	assert.False(t, w.lives(t, w.carol))
}

// The same through a join, or a new household, still on its way while the
// account is deleted.
func TestJoin_AfterTheAccountIsDeleted(t *testing.T) {
	w := newSeniorityWorld(t)
	ctx := context.Background()
	groups := services.NewGroupService(newTestGroupRepo(), newTestUserRepo())
	invite, err := groups.InviteMember(ctx, w.alice.ID, w.group.ID, "member")
	require.NoError(t, err)
	_, err = newTestUserRepo().SoftDelete(ctx, w.stranger.ID)
	require.NoError(t, err)

	_, err = groups.JoinGroup(ctx, w.stranger.ID, invite.Code)
	require.ErrorIs(t, err, api.ErrUnauthorized)
	assert.False(t, w.lives(t, w.stranger))
	_, err = groups.CreateGroup(ctx, w.stranger.ID, services.CreateGroupInput{Name: "Alone", Currency: "EUR"})
	require.ErrorIs(t, err, api.ErrUnauthorized)
	assert.False(t, w.lives(t, w.stranger))
}
