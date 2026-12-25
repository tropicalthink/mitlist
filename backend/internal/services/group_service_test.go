package services

import (
	"context"
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
	"github.com/mitlist-app/mitlist/internal/sse"
)

func TestGroupService_CreateGroup(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("CreateGroup", ctx, mock.AnythingOfType("*models.Group")).Return(nil)
		groupRepo.On("CreateMembership", ctx, mock.AnythingOfType("*models.GroupMembership")).Return(nil)

		group, err := svc.CreateGroup(ctx, userID, CreateGroupInput{Name: "My Group"})
		require.NoError(t, err)
		assert.Equal(t, "My Group", group.Name)
		assert.Equal(t, userID, group.CreatedBy)
	})

	t.Run("missing name", func(t *testing.T) {
		svc := NewGroupService(nil, nil)
		_, err := svc.CreateGroup(ctx, userID, CreateGroupInput{Name: ""})
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestGroupService_GetGroup(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetGroupByIDForUser", ctx, groupID, userID).Return(&models.Group{ID: groupID, Name: "G"}, nil)

		g, err := svc.GetGroup(ctx, userID, groupID)
		require.NoError(t, err)
		assert.Equal(t, "G", g.Name)
	})

	t.Run("not a member", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetGroupByIDForUser", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.GetGroup(ctx, userID, groupID)
		require.Error(t, err)
		assert.IsType(t, &api.PermissionDeniedError{}, err)
	})
}

func TestGroupService_UpdateGroup(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "admin"}, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID, Name: "Old"}, nil)
		groupRepo.On("UpdateGroup", ctx, mock.AnythingOfType("*models.Group")).Return(nil)

		name := "New"
		g, err := svc.UpdateGroup(ctx, userID, groupID, UpdateGroupInput{Name: &name})
		require.NoError(t, err)
		assert.Equal(t, "New", g.Name)
	})

	t.Run("any member renames it, as a feed line (D-82)", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID, Name: "Old"}, nil)
		groupRepo.On("UpdateGroup", ctx, mock.AnythingOfType("*models.Group")).Return(nil)
		groupRepo.On("RecordHouseholdChange", mock.Anything, mock.MatchedBy(func(c models.HouseholdChange) bool {
			return c.Kind == models.HouseholdChangeHouseholdEdited && c.ActorID == userID && c.Title == "New" && c.Detail == "name"
		})).Return(nil)

		name := "New"
		_, err := svc.UpdateGroup(ctx, userID, groupID, UpdateGroupInput{Name: &name})
		require.NoError(t, err)
		groupRepo.AssertCalled(t, "RecordHouseholdChange", mock.Anything, mock.Anything)
	})

	t.Run("member edits chore zones", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID, Name: "Home"}, nil)
		groupRepo.On("UpdateGroup", ctx, mock.AnythingOfType("*models.Group")).Return(nil)

		zones := []string{"Kitchen", "Bathroom"}
		g, err := svc.UpdateGroup(ctx, userID, groupID, UpdateGroupInput{ChoreZones: &zones})
		require.NoError(t, err)
		assert.Equal(t, zones, g.ChoreZones)
	})

	t.Run("a stranger edits nothing", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		name := "New"
		_, err := svc.UpdateGroup(ctx, userID, groupID, UpdateGroupInput{Name: &name})
		assert.IsType(t, &api.PermissionDeniedError{}, err)
	})
}

func TestGroupService_DeleteGroup(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "admin"}, nil)
		groupRepo.On("DeleteGroup", ctx, groupID, userID).Return(nil, nil)

		err := svc.DeleteGroup(ctx, userID, groupID)
		require.NoError(t, err)
	})
}

// Once the household is gone nobody can look up who was in it, so the
// event says so (the widget refresh needs it).
func TestGroupService_DeleteGroupNamesItsMembers(t *testing.T) {
	ctx := context.Background()
	admin := uuid.New()
	groupID := uuid.New()
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewGroupService(groupRepo, nil)
	hub, events := recordEvents(t)
	svc.SetHub(hub)
	groupRepo.On("GetMembership", ctx, groupID, admin).Return(&models.GroupMembership{Role: "admin"}, nil)
	groupRepo.On("DeleteGroup", ctx, groupID, admin).Return(nil, repositories.ErrOthersLiveHere).Once()
	groupRepo.On("DeleteGroup", ctx, groupID, admin).Return(nil, nil)

	// While Sam lives there it is Sam's too (D-82).
	var denied *api.PermissionDeniedError
	require.ErrorAs(t, svc.DeleteGroup(ctx, admin, groupID), &denied)
	assert.Equal(t, ReasonOthersLiveHere, denied.Reason)
	groupRepo.AssertNotCalled(t, "DeleteGroup", mock.Anything, mock.Anything)

	require.NoError(t, svc.DeleteGroup(ctx, admin, groupID))
	require.Equal(t, []recordedEvent{{
		Type: "group:deleted", GroupID: groupID.String(),
		Payload: map[string]string{"group_id": groupID.String(), "member_ids": admin.String()},
	}}, events())
}

func TestGroupService_InviteMember(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "admin"}, nil)
		groupRepo.On("CreateInvite", ctx, mock.AnythingOfType("*models.GroupInvite")).Return(nil)

		invite, err := svc.InviteMember(ctx, userID, groupID, "member")
		require.NoError(t, err)
		assert.NotEmpty(t, invite.Code)
		assert.Equal(t, groupID, invite.GroupID)
		// The code remembers who sent it, for the signed-out preview.
		require.NotNil(t, invite.CreatedBy)
		assert.Equal(t, userID, *invite.CreatedBy)
	})

	t.Run("plain members can invite too", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		groupRepo.On("CreateInvite", ctx, mock.AnythingOfType("*models.GroupInvite")).Return(nil)

		invite, err := svc.InviteMember(ctx, userID, groupID, "")
		require.NoError(t, err)
		assert.NotEmpty(t, invite.Code)
	})

	t.Run("non-members cannot invite", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.InviteMember(ctx, userID, groupID, "")
		require.Error(t, err)
		assert.IsType(t, &api.PermissionDeniedError{}, err)
	})

	t.Run("invalid role", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "admin"}, nil)

		_, err := svc.InviteMember(ctx, userID, groupID, "hacker")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})

	t.Run("full household cannot mint an invite", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		svc.SetMemberGate(stubMemberGate{err: &api.PaymentRequiredError{Message: "full"}})

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "admin"}, nil)

		_, err := svc.InviteMember(ctx, userID, groupID, "member")
		require.Error(t, err)
		assert.IsType(t, &api.PaymentRequiredError{}, err)
		groupRepo.AssertNotCalled(t, "CreateInvite", mock.Anything, mock.Anything)
	})

	t.Run("household with room mints an invite through the gate", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		svc.SetMemberGate(stubMemberGate{})

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		groupRepo.On("CreateInvite", ctx, mock.AnythingOfType("*models.GroupInvite")).Return(nil)

		invite, err := svc.InviteMember(ctx, userID, groupID, "")
		require.NoError(t, err)
		assert.NotEmpty(t, invite.Code)
	})
}

// stubMemberGate stands in for the billing service's premium gate.
type stubMemberGate struct{ err error }

func (g stubMemberGate) EnsureCanAddMember(context.Context, uuid.UUID) error { return g.err }

func (g stubMemberGate) EnsureRoom(context.Context, uuid.UUID, int) error { return g.err }

func TestGroupService_PreviewInvite(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()
	preview := func(view *repositories.InviteView, readErr error) (*models.InvitePreview, error) {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("ViewInvite", mock.Anything, "CODE123", &userID).Return(view, readErr)
		return NewGroupService(groupRepo, nil).PreviewInvite(ctx, userID, "  code123 ")
	}
	view := func(expires time.Duration) *repositories.InviteView {
		return &repositories.InviteView{GroupName: "Casa Verde", Members: 2,
			Invite: models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(expires)}}
	}

	t.Run("valid invite resolves to the household", func(t *testing.T) {
		p, err := preview(view(time.Hour), nil)
		require.NoError(t, err)
		assert.Equal(t, "Casa Verde", p.GroupName)
		assert.Equal(t, groupID, p.GroupID)
		assert.Equal(t, 2, p.MemberCount)
		assert.Equal(t, models.InviteStatusValid, p.Status)
	})

	t.Run("expired invite still resolves with an expired status", func(t *testing.T) {
		p, err := preview(view(-time.Hour), nil)
		require.NoError(t, err)
		assert.Equal(t, models.InviteStatusExpired, p.Status)
	})

	t.Run("existing member is told so", func(t *testing.T) {
		v := view(time.Hour)
		v.LivesThere = true
		p, err := preview(v, nil)
		require.NoError(t, err)
		assert.Equal(t, models.InviteStatusAlreadyMember, p.Status)
	})

	t.Run("unknown code is not found", func(t *testing.T) {
		_, err := preview(nil, pgx.ErrNoRows)
		var nf *api.NotFoundError
		require.ErrorAs(t, err, &nf)
	})
}

func TestGroupService_PreviewInvitePublic(t *testing.T) {
	ctx := context.Background()
	groupID, inviterID := uuid.New(), uuid.New()
	sam := "Sam"
	preview := func(inviter *string, expires time.Duration) (*models.PublicInvitePreview, error) {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("ViewInvite", mock.Anything, "SUNNY-TACO", (*uuid.UUID)(nil)).Return(&repositories.InviteView{
			GroupName: "Flat 3B", Members: 3, Inviter: inviter,
			Invite: models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "SUNNY-TACO", CreatedBy: &inviterID, ExpiresAt: time.Now().UTC().Add(expires)},
		}, nil)
		return NewGroupService(groupRepo, nil).PreviewInvitePublic(ctx, "  sunny-taco ")
	}

	t.Run("names the household and the inviter's first name", func(t *testing.T) {
		p, err := preview(&sam, time.Hour)
		require.NoError(t, err)
		assert.Equal(t, models.PublicInvitePreview{HouseholdName: "Flat 3B", InviterName: &sam, MemberCount: 3, Status: models.InviteStatusValid}, *p)

		// What goes over the wire: no ids, no emails, no last name, no code.
		raw, err := json.Marshal(p)
		require.NoError(t, err)
		var fields map[string]any
		require.NoError(t, json.Unmarshal(raw, &fields))
		assert.ElementsMatch(t, []string{"household_name", "inviter_name", "member_count", "status"}, jsonKeys(fields))
		for _, leak := range []string{groupID.String(), inviterID.String(), "SUNNY-TACO"} {
			assert.NotContains(t, string(raw), leak)
		}
	})

	t.Run("an expired code still resolves, as expired and without a name nobody has", func(t *testing.T) {
		p, err := preview(nil, -time.Hour)
		require.NoError(t, err)
		assert.Equal(t, models.InviteStatusExpired, p.Status)
		raw, _ := json.Marshal(p)
		assert.NotContains(t, string(raw), "inviter_name")
	})

	t.Run("an unknown code is not found", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("ViewInvite", mock.Anything, "NOPE", (*uuid.UUID)(nil)).Return(nil, pgx.ErrNoRows)
		_, err := NewGroupService(groupRepo, nil).PreviewInvitePublic(ctx, "nope")
		var nf *api.NotFoundError
		require.ErrorAs(t, err, &nf)
	})
}

func jsonKeys(m map[string]any) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	return out
}

func TestGroupService_JoinGroup(t *testing.T) {
	ctx := context.Background()
	userID, groupID := uuid.New(), uuid.New()
	join := func(into repositories.InvitedInto, gate memberGate) (*repositories.Joined, error) {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("Join", mock.Anything, "CODE123", userID).Return(into, &repositories.Joined{Group: &models.Group{ID: groupID}}, nil)
		svc := NewGroupService(groupRepo, nil)
		if gate != nil {
			svc.SetMemberGate(gate)
		}
		return svc.JoinGroup(ctx, userID, "  code123  ")
	}
	invited := func(expires time.Duration, members ...uuid.UUID) (into repositories.InvitedInto) {
		into.Invite = models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(expires)}
		for _, id := range members {
			into.Members = append(into.Members, models.MemberStanding{UserID: id})
		}
		return into
	}

	t.Run("a lowercase, padded code works", func(t *testing.T) {
		joined, err := join(invited(time.Hour, uuid.New()), nil)
		require.NoError(t, err)
		assert.Equal(t, groupID, joined.Group.ID)
	})

	t.Run("invite expired", func(t *testing.T) {
		_, err := join(invited(-time.Hour, uuid.New()), nil)
		assert.IsType(t, &api.ValidationError{}, err)
	})

	livesThereSince := func(ago time.Duration) (*repositories.Joined, error) {
		groupRepo, before := new(mocks.MockGroupRepo), time.Now().Add(-ago)
		groupRepo.On("Join", mock.Anything, "CODE123", userID).
			Return(invited(time.Hour, uuid.New(), userID), &repositories.Joined{Group: &models.Group{ID: groupID}, Before: &before}, nil)
		return NewGroupService(groupRepo, nil).JoinGroup(ctx, userID, "CODE123")
	}
	t.Run("already a member", func(t *testing.T) {
		_, err := livesThereSince(time.Hour)
		assert.IsType(t, &api.ConflictError{}, err)
	})

	// The answer to the first tap got lost on the way: "You're already a
	// member" left people standing before the door of their own household.
	t.Run("tapping join again just after joining", func(t *testing.T) {
		joined, err := livesThereSince(time.Minute)
		require.NoError(t, err)
		assert.Equal(t, groupID, joined.Group.ID)
	})

	t.Run("a full household", func(t *testing.T) {
		full := &api.PaymentRequiredError{Message: "full"}
		_, err := join(invited(time.Hour, uuid.New()), stubMemberGate{err: full})
		assert.Equal(t, full, err)
	})

	t.Run("a code that opens nothing", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("Join", mock.Anything, "NOPE", userID).Return(nil, nil, pgx.ErrNoRows)
		_, err := NewGroupService(groupRepo, nil).JoinGroup(ctx, userID, "nope")
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

// livesHere is who lives in a household, in move-in order.
func livesHere(ids ...uuid.UUID) (now repositories.HouseholdNow) {
	now.Zone = "UTC"
	for i, id := range ids {
		now.Members = append(now.Members, models.MemberStanding{UserID: id, MovedInAt: time.Now().Add(time.Duration(i-len(ids)) * 24 * time.Hour)})
	}
	return now
}

func household(now repositories.HouseholdNow) (*GroupService, *mocks.MockGroupRepo) {
	groupRepo := new(mocks.MockGroupRepo)
	groupRepo.On("ChangeMember", mock.Anything, mock.Anything).Return(now, nil)
	return NewGroupService(groupRepo, nil), groupRepo
}

func TestGroupService_LeaveGroup(t *testing.T) {
	ctx := context.Background()
	userID, other, groupID := uuid.New(), uuid.New(), uuid.New()

	svc, repo := household(livesHere(userID, other))
	require.NoError(t, svc.LeaveGroup(ctx, userID, groupID))
	assert.Equal(t, []repositories.MemberChange{{Leaves: true}}, repo.Changes)

	svc, repo = household(livesHere(userID))
	assert.IsType(t, &api.ValidationError{}, svc.LeaveGroup(ctx, userID, groupID), "the only member cannot leave")
	assert.Empty(t, repo.Changes)

	svc, repo = household(livesHere(other))
	assert.IsType(t, &api.NotFoundError{}, svc.LeaveGroup(ctx, userID, groupID))
	assert.Empty(t, repo.Changes)
}

func TestGroupService_RemoveMember(t *testing.T) {
	ctx := context.Background()
	userID, targetID, groupID := uuid.New(), uuid.New(), uuid.New()

	t.Run("someone who moved in after you, with a feed line", func(t *testing.T) {
		svc, repo := household(livesHere(userID, targetID))
		require.NoError(t, svc.RemoveMember(ctx, userID, groupID, targetID))
		assert.Equal(t, []repositories.MemberChange{{Leaves: true, RemovedBy: &userID, News: &models.HouseholdChange{
			GroupID: groupID, Kind: models.HouseholdChangeMemberRemoved, ActorID: userID, TargetUserID: &targetID,
		}}}, repo.Changes)
	})

	t.Run("not someone who moved in before you", func(t *testing.T) {
		svc, repo := household(livesHere(targetID, userID))
		var denied *api.PermissionDeniedError
		require.ErrorAs(t, svc.RemoveMember(ctx, userID, groupID, targetID), &denied)
		assert.Equal(t, ReasonMovedInBeforeYou, denied.Reason)
		assert.Empty(t, repo.Changes)
	})

	t.Run("a guest nobody has seen for a week, whoever moved in first", func(t *testing.T) {
		now := livesHere(targetID, userID)
		seen := time.Now().Add(-8 * 24 * time.Hour)
		now.Members[0].IsGuest, now.Members[0].LastSeenAt = true, &seen
		svc, repo := household(now)
		require.NoError(t, svc.RemoveMember(ctx, userID, groupID, targetID))
		assert.Len(t, repo.Changes, 1)
	})

	t.Run("non-member is denied", func(t *testing.T) {
		svc, repo := household(livesHere(targetID))
		assert.IsType(t, &api.PermissionDeniedError{}, svc.RemoveMember(ctx, userID, groupID, targetID))
		assert.Empty(t, repo.Changes)
	})
}

// Who moved in first decides (D-82): the rules on a household's standing.
func TestStanding(t *testing.T) {
	now := time.Now()
	ago := func(days float64) time.Time { return now.Add(-time.Duration(days * 24 * float64(time.Hour))) }
	a, b, c := uuid.New(), uuid.New(), uuid.New()
	st := func(members ...models.MemberStanding) standing { return newStanding(members, now) }

	t.Run("order is move-in day, ties by user id", func(t *testing.T) {
		low, high := a, b
		if high.String() < low.String() {
			low, high = high, low
		}
		s := st(models.MemberStanding{UserID: high, MovedInAt: ago(3)}, models.MemberStanding{UserID: low, MovedInAt: ago(3)},
			models.MemberStanding{UserID: c, MovedInAt: ago(5)})
		first, _ := s.longestStanding()
		assert.Equal(t, c, first)
		assert.True(t, s.canRemove(low, high))
		assert.False(t, s.canRemove(high, low))
		assert.False(t, s.canRemove(low, low), "removing yourself is leaving")
		assert.False(t, s.canRemove(uuid.New(), high), "an outsider removes nobody")
	})

	t.Run("a guest unseen for more than a week anyone removes", func(t *testing.T) {
		seen6, seen8 := ago(6), ago(8)
		s := st(models.MemberStanding{UserID: a, MovedInAt: ago(30), IsGuest: true, LastSeenAt: &seen6},
			models.MemberStanding{UserID: b, MovedInAt: ago(1)})
		assert.False(t, s.canRemove(b, a))
		assert.True(t, s.canAskMovedOut(b, a))
		s = st(models.MemberStanding{UserID: a, MovedInAt: ago(30), IsGuest: true, LastSeenAt: &seen8},
			models.MemberStanding{UserID: b, MovedInAt: ago(1)})
		assert.True(t, s.canRemove(b, a))
		assert.False(t, s.canAskMovedOut(b, a), "offered Remove instead")
		s = st(models.MemberStanding{UserID: a, MovedInAt: ago(30), LastSeenAt: &seen8},
			models.MemberStanding{UserID: b, MovedInAt: ago(1)})
		assert.False(t, s.canRemove(b, a), "an account is asked, not removed")
	})

	t.Run("moved out: refused while asked, leaving or in the quiet", func(t *testing.T) {
		day := now.AddDate(0, 0, 7)
		contested29, contested31 := ago(29), ago(31)
		refusal := func(m models.MemberStanding) string {
			m.UserID, m.MovedInAt = a, ago(30)
			err := st(m, models.MemberStanding{UserID: b, MovedInAt: ago(1)}).movedOutRefusal(b, a)
			var conflict *api.ConflictError
			if errors.As(err, &conflict) {
				return conflict.Reason
			}
			if err != nil {
				return err.Error()
			}
			return ""
		}
		assert.Equal(t, "", refusal(models.MemberStanding{}))
		assert.Equal(t, ReasonAlreadyAsked, refusal(models.MemberStanding{LeavesOn: &day, LeaveRequestedBy: &c}))
		assert.Equal(t, ReasonAlreadyLeaving, refusal(models.MemberStanding{LeavesOn: &day}))
		assert.Equal(t, ReasonAskedRecently, refusal(models.MemberStanding{LeaveContestedAt: &contested29}))
		assert.Equal(t, "", refusal(models.MemberStanding{LeaveContestedAt: &contested31}))
	})

	t.Run("undo: the remover or anyone who moved in before, for 24 hours", func(t *testing.T) {
		s := st(models.MemberStanding{UserID: a, MovedInAt: ago(30)}, models.MemberStanding{UserID: b, MovedInAt: ago(20)})
		removed := func(by uuid.UUID, left time.Time) models.PastMembership {
			return models.PastMembership{UserID: c, MovedInAt: ago(25), LeftAt: left, RemovedBy: &by}
		}
		assert.NoError(t, s.canRestore(a, removed(a, ago(0.5))))
		assert.NoError(t, s.canRestore(b, removed(b, ago(0.5))), "the remover, though c moved in before them")
		assert.Error(t, s.canRestore(b, removed(a, ago(0.5))), "b moved in after c")
		assert.Error(t, s.canRestore(a, removed(a, ago(1.1))), "more than 24 hours")
		assert.Error(t, s.canRestore(a, models.PastMembership{UserID: c, MovedInAt: ago(25), LeftAt: ago(0.1)}), "left of their own accord")
	})
}

// Ending a membership tells the household to refetch the person's
// calendar: their shares with it ended in the same statement.
func TestGroupService_EndingAMembershipRefreshesSharedCalendars(t *testing.T) {
	ctx := context.Background()
	userID, adminID, groupID := uuid.New(), uuid.New(), uuid.New()
	capture := func(svc *GroupService) *[]sse.Event {
		var seen []sse.Event
		hub := sse.New()
		hub.OnPublish(func(e sse.Event) { seen = append(seen, e) })
		svc.SetHub(hub)
		return &seen
	}
	calendarEvent := func(t *testing.T, seen []sse.Event, user uuid.UUID) {
		t.Helper()
		for _, e := range seen {
			if e.Type == EventCalendarExternalChanged {
				assert.Equal(t, groupID.String(), e.GroupID)
				assert.JSONEq(t, `{"user_id":"`+user.String()+`"}`, string(e.Payload))
				return
			}
		}
		t.Fatalf("no %s event in %+v", EventCalendarExternalChanged, seen)
	}

	t.Run("leave", func(t *testing.T) {
		svc, _ := household(livesHere(adminID, userID))
		seen := capture(svc)
		require.NoError(t, svc.LeaveGroup(ctx, userID, groupID))
		calendarEvent(t, *seen, userID)
	})
	t.Run("removal", func(t *testing.T) {
		svc, _ := household(livesHere(adminID, userID))
		seen := capture(svc)
		require.NoError(t, svc.RemoveMember(ctx, adminID, groupID, userID))
		calendarEvent(t, *seen, userID)
	})
	t.Run("a refused leave tells nobody", func(t *testing.T) {
		svc, _ := household(livesHere(adminID))
		seen := capture(svc)
		require.Error(t, svc.LeaveGroup(ctx, userID, groupID))
		assert.Empty(t, *seen)
	})
}
