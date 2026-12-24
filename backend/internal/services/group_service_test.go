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
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{GroupID: groupID, UserID: userID}}, nil)
		groupRepo.On("DeleteGroup", ctx, groupID).Return(nil, nil)

		err := svc.DeleteGroup(ctx, userID, groupID)
		require.NoError(t, err)
	})
}

// Once the household is gone nobody can look up who was in it, so the
// event says so (the widget refresh needs it).
func TestGroupService_DeleteGroupNamesItsMembers(t *testing.T) {
	ctx := context.Background()
	admin, sam := uuid.New(), uuid.New()
	groupID := uuid.New()
	groupRepo := new(mocks.MockGroupRepo)
	svc := NewGroupService(groupRepo, nil)
	hub, events := recordEvents(t)
	svc.SetHub(hub)
	groupRepo.On("GetMembership", ctx, groupID, admin).Return(&models.GroupMembership{Role: "admin"}, nil)
	groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
		{GroupID: groupID, UserID: admin}, {GroupID: groupID, UserID: sam},
	}, nil).Once()
	groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{GroupID: groupID, UserID: admin}}, nil)
	groupRepo.On("DeleteGroup", ctx, groupID).Return(nil, nil)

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

func TestGroupService_PreviewInvite(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()
	group := &models.Group{ID: groupID, Name: "Casa Verde"}

	t.Run("valid invite resolves to the household", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(group, nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{
			{UserID: uuid.New()}, {UserID: uuid.New()},
		}, nil)

		p, err := svc.PreviewInvite(ctx, userID, "  code123 ")
		require.NoError(t, err)
		assert.Equal(t, "Casa Verde", p.GroupName)
		assert.Equal(t, groupID, p.GroupID)
		assert.Equal(t, 2, p.MemberCount)
		assert.Equal(t, models.InviteStatusValid, p.Status)
		// Looking never joins.
		groupRepo.AssertNotCalled(t, "CreateMembership", mock.Anything, mock.Anything)
	})

	t.Run("expired invite still resolves with an expired status", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(-time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(group, nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{}, nil)

		p, err := svc.PreviewInvite(ctx, userID, "CODE123")
		require.NoError(t, err)
		assert.Equal(t, models.InviteStatusExpired, p.Status)
	})

	t.Run("existing member is told so", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(group, nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{UserID: userID}}, nil)

		p, err := svc.PreviewInvite(ctx, userID, "CODE123")
		require.NoError(t, err)
		assert.Equal(t, models.InviteStatusAlreadyMember, p.Status)
		assert.Equal(t, 1, p.MemberCount)
	})

	t.Run("unknown code is not found", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("GetInviteByCode", ctx, "NOPE").Return(nil, pgx.ErrNoRows)

		_, err := svc.PreviewInvite(ctx, userID, "nope")
		var nf *api.NotFoundError
		require.ErrorAs(t, err, &nf)
	})
}

func TestGroupService_PreviewInvitePublic(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	inviterID := uuid.New()
	group := &models.Group{ID: groupID, Name: "Flat 3B"}
	live := time.Now().UTC().Add(time.Hour)

	setup := func(invite *models.GroupInvite, members []models.GroupMembership) (*GroupService, *mocks.MockGroupRepo, *mocks.MockUserRepo) {
		groupRepo := new(mocks.MockGroupRepo)
		userRepo := new(mocks.MockUserRepo)
		groupRepo.On("GetInviteByCode", ctx, invite.Code).Return(invite, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(group, nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return(members, nil)
		return NewGroupService(groupRepo, userRepo), groupRepo, userRepo
	}
	invite := func(expires time.Time, inviter *uuid.UUID) *models.GroupInvite {
		return &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "SUNNY-TACO", ExpiresAt: expires, CreatedBy: inviter}
	}

	t.Run("names the household and the inviter's first name", func(t *testing.T) {
		svc, _, userRepo := setup(invite(live, &inviterID), []models.GroupMembership{
			{UserID: inviterID}, {UserID: uuid.New()}, {UserID: uuid.New()},
		})
		userRepo.On("GetByID", ctx, inviterID).Return(&models.User{
			ID: inviterID, FirstName: " Sam ", LastName: "Okafor", Email: "sam@example.com", IsActive: true,
		}, nil)

		p, err := svc.PreviewInvitePublic(ctx, "  sunny-taco ")
		require.NoError(t, err)
		assert.Equal(t, "Flat 3B", p.HouseholdName)
		require.NotNil(t, p.InviterName)
		assert.Equal(t, "Sam", *p.InviterName)
		assert.Equal(t, 3, p.MemberCount)
		assert.Equal(t, models.InviteStatusValid, p.Status)

		// What goes over the wire: no ids, no emails, no last name, no code.
		raw, err := json.Marshal(p)
		require.NoError(t, err)
		var fields map[string]any
		require.NoError(t, json.Unmarshal(raw, &fields))
		assert.ElementsMatch(t, []string{"household_name", "inviter_name", "member_count", "status"}, jsonKeys(fields))
		for _, leak := range []string{groupID.String(), inviterID.String(), "sam@example.com", "Okafor", "SUNNY-TACO"} {
			assert.NotContains(t, string(raw), leak)
		}
	})

	t.Run("an inviter who left is not named", func(t *testing.T) {
		svc, _, userRepo := setup(invite(live, &inviterID), []models.GroupMembership{{UserID: uuid.New()}})

		p, err := svc.PreviewInvitePublic(ctx, "SUNNY-TACO")
		require.NoError(t, err)
		assert.Nil(t, p.InviterName)
		userRepo.AssertNotCalled(t, "GetByID", mock.Anything, mock.Anything)

		raw, _ := json.Marshal(p)
		assert.NotContains(t, string(raw), "inviter_name")
	})

	t.Run("a deactivated inviter is not named", func(t *testing.T) {
		svc, _, userRepo := setup(invite(live, &inviterID), []models.GroupMembership{{UserID: inviterID}})
		userRepo.On("GetByID", ctx, inviterID).Return(&models.User{ID: inviterID, FirstName: "Sam", IsActive: false}, nil)

		p, err := svc.PreviewInvitePublic(ctx, "SUNNY-TACO")
		require.NoError(t, err)
		assert.Nil(t, p.InviterName)
	})

	t.Run("a code minted before inviters were recorded has no name", func(t *testing.T) {
		svc, _, userRepo := setup(invite(live, nil), []models.GroupMembership{{UserID: inviterID}})

		p, err := svc.PreviewInvitePublic(ctx, "SUNNY-TACO")
		require.NoError(t, err)
		assert.Nil(t, p.InviterName)
		assert.Equal(t, "Flat 3B", p.HouseholdName)
		userRepo.AssertNotCalled(t, "GetByID", mock.Anything, mock.Anything)
	})

	t.Run("an expired code still resolves, as expired", func(t *testing.T) {
		svc, _, userRepo := setup(invite(time.Now().UTC().Add(-time.Hour), &inviterID), []models.GroupMembership{{UserID: inviterID}})
		userRepo.On("GetByID", ctx, inviterID).Return(&models.User{ID: inviterID, FirstName: "Sam", IsActive: true}, nil)

		p, err := svc.PreviewInvitePublic(ctx, "SUNNY-TACO")
		require.NoError(t, err)
		assert.Equal(t, models.InviteStatusExpired, p.Status)
	})

	t.Run("an unknown code is not found", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("GetInviteByCode", ctx, "NOPE").Return(nil, pgx.ErrNoRows)

		_, err := svc.PreviewInvitePublic(ctx, "nope")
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
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)
		groupRepo.On("CreateMembership", ctx, mock.AnythingOfType("*models.GroupMembership")).Return(nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID}, nil)

		g, err := svc.JoinGroup(ctx, userID, "CODE123")
		require.NoError(t, err)
		assert.Equal(t, groupID, g.ID)
	})

	t.Run("one code admits several people until it expires", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "SHARED", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "SHARED").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, mock.Anything).Return(nil, pgx.ErrNoRows)
		groupRepo.On("CreateMembership", ctx, mock.AnythingOfType("*models.GroupMembership")).Return(nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID}, nil)

		first := uuid.New()
		second := uuid.New()
		_, err := svc.JoinGroup(ctx, first, "SHARED")
		require.NoError(t, err)
		_, err = svc.JoinGroup(ctx, second, "SHARED")
		require.NoError(t, err)

		groupRepo.AssertNumberOfCalls(t, "CreateMembership", 2)
	})

	t.Run("normalizes lowercase and padded code", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)
		groupRepo.On("CreateMembership", ctx, mock.AnythingOfType("*models.GroupMembership")).Return(nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID}, nil)

		g, err := svc.JoinGroup(ctx, userID, "  code123  ")
		require.NoError(t, err)
		assert.Equal(t, groupID, g.ID)
	})

	t.Run("invite expired", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)

		invite := &models.GroupInvite{GroupID: groupID, Code: "EXPIRED", ExpiresAt: time.Now().UTC().Add(-time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "EXPIRED").Return(invite, nil)

		_, err := svc.JoinGroup(ctx, userID, "EXPIRED")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})

	t.Run("already a member", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{}, nil)

		_, err := svc.JoinGroup(ctx, userID, "CODE")
		require.Error(t, err)
		assert.IsType(t, &api.ConflictError{}, err)
	})

	// The answer to the first tap got lost on the way: "You're already a
	// member" left people standing before the door of their own household.
	t.Run("tapping join again just after joining", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{JoinedAt: time.Now().Add(-time.Minute)}, nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID}, nil)

		g, err := svc.JoinGroup(ctx, userID, "CODE")
		require.NoError(t, err)
		assert.Equal(t, groupID, g.ID)
		groupRepo.AssertNotCalled(t, "CreateMembership", mock.Anything, mock.Anything)
	})
}

func TestGroupService_LeaveGroup(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{UserID: userID}, {UserID: uuid.New()}}, nil)
		groupRepo.On("EndMembership", ctx, mock.AnythingOfType("uuid.UUID")).Return(nil)

		err := svc.LeaveGroup(ctx, userID, groupID)
		require.NoError(t, err)
	})

	t.Run("the only member cannot leave", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)

		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{ID: uuid.New(), Role: "admin"}, nil)
		groupRepo.On("ListMembershipsByGroup", ctx, groupID).Return([]models.GroupMembership{{UserID: userID, Role: "admin"}}, nil)

		err := svc.LeaveGroup(ctx, userID, groupID)
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestGroupService_RemoveMember(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()
	targetID := uuid.New()
	now := time.Now()
	// standing lists who lives there; first moved in first.
	standing := func(first, second uuid.UUID) []models.MemberStanding {
		return []models.MemberStanding{
			{UserID: first, MovedInAt: now.Add(-48 * time.Hour)},
			{UserID: second, MovedInAt: now.Add(-24 * time.Hour)},
		}
	}
	household := func(t *testing.T, members []models.MemberStanding) *mocks.MockGroupRepo {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("GetMembership", ctx, groupID, targetID).Return(&models.GroupMembership{ID: uuid.New(), UserID: targetID, Role: "member"}, nil)
		groupRepo.On("ListMemberStanding", ctx, groupID).Return(members, nil)
		return groupRepo
	}

	t.Run("someone who moved in after you", func(t *testing.T) {
		groupRepo := household(t, standing(userID, targetID))
		groupRepo.On("RemoveMembership", ctx, mock.AnythingOfType("uuid.UUID"), userID).Return(nil)
		groupRepo.On("ExpireInvites", ctx, groupID).Return(nil)

		require.NoError(t, NewGroupService(groupRepo, nil).RemoveMember(ctx, userID, groupID, targetID))
		groupRepo.AssertCalled(t, "RemoveMembership", ctx, mock.AnythingOfType("uuid.UUID"), userID)
	})

	t.Run("not someone who moved in before you", func(t *testing.T) {
		groupRepo := household(t, standing(targetID, userID))

		err := NewGroupService(groupRepo, nil).RemoveMember(ctx, userID, groupID, targetID)
		var denied *api.PermissionDeniedError
		require.ErrorAs(t, err, &denied)
		assert.Equal(t, ReasonMovedInBeforeYou, denied.Reason)
		groupRepo.AssertNotCalled(t, "RemoveMembership", mock.Anything, mock.Anything, mock.Anything)
	})

	t.Run("a guest nobody has seen for a week, whoever moved in first", func(t *testing.T) {
		seen := now.Add(-8 * 24 * time.Hour)
		members := standing(targetID, userID)
		members[0].IsGuest, members[0].LastSeenAt = true, &seen
		groupRepo := household(t, members)
		groupRepo.On("RemoveMembership", ctx, mock.AnythingOfType("uuid.UUID"), userID).Return(nil)
		groupRepo.On("ExpireInvites", ctx, groupID).Return(nil)

		require.NoError(t, NewGroupService(groupRepo, nil).RemoveMember(ctx, userID, groupID, targetID))
	})

	t.Run("non-member is denied", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		err := NewGroupService(groupRepo, nil).RemoveMember(ctx, userID, groupID, targetID)
		assert.IsType(t, &api.PermissionDeniedError{}, err)
		groupRepo.AssertNotCalled(t, "RemoveMembership", mock.Anything, mock.Anything, mock.Anything)
	})
}

// stubMemberOrderSyncer records rotation rebuild requests and fails with err.
type stubMemberOrderSyncer struct {
	groupIDs []uuid.UUID
	err      error
}

func (s *stubMemberOrderSyncer) SyncMemberOrderForGroup(_ context.Context, groupID uuid.UUID) error {
	s.groupIDs = append(s.groupIDs, groupID)
	return s.err
}

// attachChoreRotation gives svc a real ChoreService over one chore whose
// rotation starts as order. members is the household after the change, and
// the rebuild must write want. Contexts are matched loosely because the
// rebuild runs on a context detached from the request.
func attachChoreRotation(svc *GroupService, groupRepo *mocks.MockGroupRepo, groupID uuid.UUID, order, members, want []uuid.UUID) *mocks.MockChoreRepo {
	choreRepo := new(mocks.MockChoreRepo)
	svc.SetMemberOrderSyncer(NewChoreService(choreRepo, groupRepo, nil))

	memberships := make([]models.GroupMembership, 0, len(members))
	for _, id := range members {
		memberships = append(memberships, models.GroupMembership{GroupID: groupID, UserID: id})
	}
	choreID := uuid.New()
	groupRepo.On("ListMembershipsByGroup", mock.Anything, groupID).Return(memberships, nil)
	choreRepo.On("ListChoresByGroup", mock.Anything, groupID, rebuildChorePageSize, 0).Return([]models.Chore{{ID: choreID, GroupID: groupID}}, nil)
	choreRepo.On("GetRotationStatesByChoreIDs", mock.Anything, []uuid.UUID{choreID}).Return([]models.ChoreRotationState{
		{ID: uuid.New(), ChoreID: choreID, MemberOrder: order},
	}, nil)
	choreRepo.On("BulkUpdateRotationStates", mock.Anything, mock.MatchedBy(func(states []models.ChoreRotationState) bool {
		return len(states) == 1 && states[0].ChoreID == choreID && assert.ObjectsAreEqual(want, states[0].MemberOrder)
	})).Return(nil)
	return choreRepo
}

// A chore created before someone joined must still rotate to them, and stop
// rotating to someone who left (plans/048 stage 1).
func TestGroupService_MembershipChangesRebuildChoreRotations(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	founder := uuid.New()
	flatmate := uuid.New()

	t.Run("join adds the new member to an existing chore", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)
		choreRepo := attachChoreRotation(svc, groupRepo, groupID,
			[]uuid.UUID{founder}, []uuid.UUID{founder, flatmate}, []uuid.UUID{founder, flatmate})

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, flatmate).Return(nil, pgx.ErrNoRows)
		groupRepo.On("CreateMembership", ctx, mock.AnythingOfType("*models.GroupMembership")).Return(nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID}, nil)

		_, err := svc.JoinGroup(ctx, flatmate, "CODE123")
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})

	t.Run("leaving takes the member out of the rotation", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		// Who lives there as they leave; the rebuild after reads who is left.
		groupRepo.On("ListMembershipsByGroup", mock.Anything, groupID).Return([]models.GroupMembership{
			{GroupID: groupID, UserID: founder}, {GroupID: groupID, UserID: flatmate},
		}, nil).Once()
		choreRepo := attachChoreRotation(svc, groupRepo, groupID,
			[]uuid.UUID{founder, flatmate}, []uuid.UUID{founder}, []uuid.UUID{founder})

		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, flatmate).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("EndMembership", ctx, mock.AnythingOfType("uuid.UUID")).Return(nil)

		err := svc.LeaveGroup(ctx, flatmate, groupID)
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})

	t.Run("removal takes the member out of the rotation", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		choreRepo := attachChoreRotation(svc, groupRepo, groupID,
			[]uuid.UUID{founder, flatmate}, []uuid.UUID{founder}, []uuid.UUID{founder})

		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, founder).Return(&models.GroupMembership{Role: "member"}, nil)
		groupRepo.On("GetMembership", ctx, groupID, flatmate).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("ListMemberStanding", ctx, groupID).Return([]models.MemberStanding{
			{UserID: founder, MovedInAt: time.Now().Add(-48 * time.Hour)},
			{UserID: flatmate, MovedInAt: time.Now().Add(-24 * time.Hour)},
		}, nil)
		groupRepo.On("RemoveMembership", ctx, mock.AnythingOfType("uuid.UUID"), founder).Return(nil)
		groupRepo.On("ExpireInvites", ctx, groupID).Return(nil)

		err := svc.RemoveMember(ctx, founder, groupID, flatmate)
		require.NoError(t, err)
		choreRepo.AssertExpectations(t)
	})

	t.Run("a failed rebuild does not fail the join", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)
		syncer := &stubMemberOrderSyncer{err: assert.AnError}
		svc.SetMemberOrderSyncer(syncer)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, flatmate).Return(nil, pgx.ErrNoRows)
		groupRepo.On("CreateMembership", ctx, mock.AnythingOfType("*models.GroupMembership")).Return(nil)
		groupRepo.On("GetGroupByID", ctx, groupID).Return(&models.Group{ID: groupID}, nil)

		g, err := svc.JoinGroup(ctx, flatmate, "CODE123")
		require.NoError(t, err)
		assert.Equal(t, groupID, g.ID)
		assert.Equal(t, []uuid.UUID{groupID}, syncer.groupIDs)
	})

	t.Run("a failed join does not rebuild", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, mock.Anything).Return(nil)
		syncer := &stubMemberOrderSyncer{}
		svc.SetMemberOrderSyncer(syncer)

		invite := &models.GroupInvite{ID: uuid.New(), GroupID: groupID, Code: "CODE123", ExpiresAt: time.Now().UTC().Add(time.Hour)}
		groupRepo.On("GetInviteByCode", ctx, "CODE123").Return(invite, nil)
		groupRepo.On("GetMembership", ctx, groupID, flatmate).Return(&models.GroupMembership{}, nil)

		_, err := svc.JoinGroup(ctx, flatmate, "CODE123")
		require.Error(t, err)
		assert.Empty(t, syncer.groupIDs)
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
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		seen := capture(svc)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("EndMembership", ctx, mock.AnythingOfType("uuid.UUID")).Return(nil)
		groupRepo.On("ListMembershipsByGroup", mock.Anything, groupID).Return([]models.GroupMembership{{UserID: userID}, {UserID: adminID}}, nil).Maybe()
		require.NoError(t, svc.LeaveGroup(ctx, userID, groupID))
		calendarEvent(t, *seen, userID)
	})
	t.Run("removal", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		seen := capture(svc)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, adminID).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{ID: uuid.New(), Role: "member"}, nil)
		groupRepo.On("ListMemberStanding", ctx, groupID).Return([]models.MemberStanding{
			{UserID: adminID, MovedInAt: time.Now().Add(-48 * time.Hour)},
			{UserID: userID, MovedInAt: time.Now().Add(-24 * time.Hour)},
		}, nil)
		groupRepo.On("RemoveMembership", ctx, mock.AnythingOfType("uuid.UUID"), adminID).Return(nil)
		groupRepo.On("ExpireInvites", ctx, groupID).Return(nil)
		groupRepo.On("ListMembershipsByGroup", mock.Anything, groupID).Return([]models.GroupMembership{}, nil).Maybe()
		require.NoError(t, svc.RemoveMember(ctx, adminID, groupID, userID))
		calendarEvent(t, *seen, userID)
	})
	t.Run("a refused leave tells nobody", func(t *testing.T) {
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewGroupService(groupRepo, nil)
		seen := capture(svc)
		groupRepo.On("WithTx", ctx, mock.Anything).Return(nil)
		groupRepo.On("LockGroup", ctx, groupID).Return(nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)
		require.Error(t, svc.LeaveGroup(ctx, userID, groupID))
		assert.Empty(t, *seen)
	})
}
