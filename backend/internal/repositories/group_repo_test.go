package repositories

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func TestGroupRepository_CreateGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	group := &models.Group{
		Name:        "Home",
		Description: strPtr("Our home"),
		Currency:    "USD",
		CreatedBy:   fixedUUID(),
	}

	mock.ExpectQuery("INSERT INTO groups").
		WithArgs(pgxmock.AnyArg(), group.Name, group.Description, group.Currency, pgxmock.AnyArg(), group.CreatedBy, pgxmock.AnyArg(), pgxmock.AnyArg(), "").
		WillReturnRows(pgxmock.NewRows([]string{"time_zone"}).AddRow("UTC"))

	err := repo.CreateGroup(context.Background(), group)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, group.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetGroupByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "name", "description", "currency", "chore_zones", "created_by", "created_at", "updated_at", "time_zone"}).
		AddRow(id, "Home", nil, "USD", []string{}, fixedUUID(), fixedTime(), fixedTime(), "UTC")

	mock.ExpectQuery("SELECT .* FROM groups WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	group, err := repo.GetGroupByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, group.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetGroupByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM groups WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	group, err := repo.GetGroupByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, group)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetGroupByIDForUser(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()
	userID := uuid.New()

	rows := pgxmock.NewRows([]string{"id", "name", "description", "currency", "chore_zones", "created_by", "created_at", "updated_at", "member_count", "time_zone"}).
		AddRow(id, "Home", nil, "USD", []string{}, userID, fixedTime(), fixedTime(), 3, "UTC")

	mock.ExpectQuery("SELECT .* FROM groups g JOIN group_memberships gm").
		WithArgs(id, userID).
		WillReturnRows(rows)

	group, err := repo.GetGroupByIDForUser(context.Background(), id, userID)
	require.NoError(t, err)
	assert.Equal(t, id, group.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_ListGroupsByUser(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	userID := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "name", "description", "currency", "chore_zones", "created_by", "created_at", "updated_at", "member_count", "time_zone"}).
		AddRow(fixedUUID(), "Home", nil, "USD", []string{}, userID, fixedTime(), fixedTime(), 2, "UTC")

	mock.ExpectQuery("SELECT .* FROM groups g JOIN group_memberships gm").
		WithArgs(userID, 50, 0, nil).
		WillReturnRows(rows)

	groups, err := repo.ListGroupsByUser(context.Background(), userID, 0, 0)
	require.NoError(t, err)
	assert.Len(t, groups, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_UpdateGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("UPDATE groups SET").
		WithArgs("New Name", pgxmock.AnyArg(), pgxmock.AnyArg(), id, pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	group := &models.Group{ID: id, Name: "New Name"}
	err := repo.UpdateGroup(context.Background(), group)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_DeleteGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("DELETE FROM groups WHERE id = .*").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"id", "object_key"}).AddRow(id, strPtr("groups/a/photo.jpg")))

	keys, err := repo.DeleteGroup(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, []string{"groups/a/photo.jpg"}, keys)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_CreateMembership(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	m := &models.GroupMembership{
		GroupID: fixedUUID(),
		UserID:  fixedUUID(),
		Role:    "admin",
	}

	mock.ExpectQuery("INSERT INTO group_memberships").
		WithArgs(pgxmock.AnyArg(), m.GroupID, m.UserID, m.Role, pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(fixedUUID()))

	err := repo.CreateMembership(context.Background(), m)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, m.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_CreateMembership_RejoinKeepsOldRow(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	oldID := fixedUUID()

	m := &models.GroupMembership{
		ID:      uuid.New(),
		GroupID: fixedUUID(),
		UserID:  fixedUUID(),
		Role:    "member",
	}

	// A former member rejoining hits ON CONFLICT ... DO UPDATE and the query
	// returns the id of the retired row, which the caller must carry on using.
	mock.ExpectQuery("INSERT INTO group_memberships .* ON CONFLICT").
		WithArgs(m.ID, m.GroupID, m.UserID, m.Role, pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(oldID))

	err := repo.CreateMembership(context.Background(), m)
	require.NoError(t, err)
	assert.Equal(t, oldID, m.ID)
	assert.Nil(t, m.LeftAt)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_CreateMembership_ActiveMemberIsRejected(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	m := &models.GroupMembership{
		GroupID: fixedUUID(),
		UserID:  fixedUUID(),
		Role:    "member",
	}

	// The conflict update is guarded by left_at IS NOT NULL, so an active
	// member produces no row at all.
	mock.ExpectQuery("INSERT INTO group_memberships").
		WithArgs(pgxmock.AnyArg(), m.GroupID, m.UserID, m.Role, pgxmock.AnyArg()).
		WillReturnRows(pgxmock.NewRows([]string{"id"}))

	err := repo.CreateMembership(context.Background(), m)
	require.ErrorIs(t, err, ErrMembershipExists)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetMembership(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	gid := fixedUUID()
	uid := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "user_id", "role", "joined_at"}).
		AddRow(fixedUUID(), gid, uid, "member", fixedTime())

	mock.ExpectQuery("SELECT .* FROM group_memberships WHERE group_id = .* AND user_id = .*").
		WithArgs(gid, uid).
		WillReturnRows(rows)

	m, err := repo.GetMembership(context.Background(), gid, uid)
	require.NoError(t, err)
	assert.Equal(t, "member", m.Role)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetMembership_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	gid := fixedUUID()
	uid := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM group_memberships WHERE group_id = .* AND user_id = .*").
		WithArgs(gid, uid).
		WillReturnError(pgx.ErrNoRows)

	m, err := repo.GetMembership(context.Background(), gid, uid)
	require.Error(t, err)
	assert.Nil(t, m)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_UpdateMembership(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("UPDATE group_memberships SET role = .* WHERE id = .*").
		WithArgs("admin", id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	m := &models.GroupMembership{ID: id, Role: "admin"}
	err := repo.UpdateMembership(context.Background(), m)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_EndMembership(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	groupID, userID := uuid.New(), uuid.New()

	// Soft removal: the row is stamped, never deleted, so the person's
	// history in the group keeps its name. The same statement drops their
	// calendar shares with the household, and a household left without an
	// admin gets one.
	mock.ExpectExec("SELECT 1 FROM groups .* FOR UPDATE").WithArgs(id).WillReturnResult(pgxmock.NewResult("SELECT", 1))
	mock.ExpectQuery("(?s)WITH ended AS \\(\\s*UPDATE group_memberships SET left_at = now\\(\\) WHERE left_at IS NULL AND id = .*DELETE FROM external_calendar_shares").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"group_id", "user_id"}).AddRow(groupID, userID))
	mock.ExpectExec("UPDATE group_memberships gm SET role = 'admin'").
		WithArgs([]uuid.UUID{groupID}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	// Their chore turns pass on: rotations pruned, turns handed on, the rest dropped.
	for _, query := range []string{"WITH pruned AS", "WITH turn AS", "DELETE FROM chore_assignments"} {
		mock.ExpectExec(query).WithArgs([]uuid.UUID{groupID}).WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	}
	// Their claims on items and the dinners they were to cook are let go.
	for _, query := range []string{"UPDATE list_items li", "UPDATE meal_plans mp"} {
		mock.ExpectExec(query).WithArgs([]uuid.UUID{groupID}, []uuid.UUID{userID}).WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	}

	err := repo.EndMembership(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_CreateInvite(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	inviter := uuid.New()
	invite := &models.GroupInvite{
		GroupID:   fixedUUID(),
		Code:      "code123",
		ExpiresAt: fixedTime(),
		CreatedBy: &inviter,
	}

	mock.ExpectExec("INSERT INTO group_invites").
		WithArgs(pgxmock.AnyArg(), invite.GroupID, invite.Code, invite.ExpiresAt, &inviter, (*string)(nil), (*time.Time)(nil)).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))

	err := repo.CreateInvite(context.Background(), invite)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

// An invite with a spoken code first lets go of the same code where it has
// been dead a week, then stores it with its own end.
func TestGroupRepository_CreateInvite_SpokenCode(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	spoken := "K7MQ"
	spokenEnd := fixedTime().Add(48 * time.Hour)
	invite := &models.GroupInvite{
		GroupID: fixedUUID(), Code: "code123", ExpiresAt: fixedTime(),
		SpokenCode: &spoken, SpokenExpiresAt: &spokenEnd,
	}

	mock.ExpectExec("UPDATE group_invites SET spoken_code = NULL").
		WithArgs("K7MQ").
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	mock.ExpectExec("INSERT INTO group_invites").
		WithArgs(pgxmock.AnyArg(), invite.GroupID, invite.Code, invite.ExpiresAt, (*uuid.UUID)(nil), &spoken, &spokenEnd).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))

	require.NoError(t, repo.CreateInvite(context.Background(), invite))
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetInviteByCode(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	id := fixedUUID()
	inviter := uuid.New()
	rows := pgxmock.NewRows([]string{"id", "group_id", "code", "expires_at", "created_by", "spoken_code", "spoken_expires_at"}).
		AddRow(id, fixedUUID(), "code123", fixedTime(), &inviter, (*string)(nil), (*time.Time)(nil))

	mock.ExpectQuery("SELECT .* FROM group_invites WHERE code = .* OR spoken_code = .*").
		WithArgs("code123").
		WillReturnRows(rows)

	invite, err := repo.GetInviteByCode(context.Background(), "code123")
	require.NoError(t, err)
	assert.Equal(t, "code123", invite.Code)
	require.NotNil(t, invite.CreatedBy)
	assert.Equal(t, inviter, *invite.CreatedBy)
	assert.NoError(t, mock.ExpectationsWereMet())
}

// Codes minted before migration 000079 have no recorded inviter.
func TestGroupRepository_GetInviteByCode_NoInviter(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	rows := pgxmock.NewRows([]string{"id", "group_id", "code", "expires_at", "created_by", "spoken_code", "spoken_expires_at"}).
		AddRow(fixedUUID(), fixedUUID(), "OLD-CODE", fixedTime(), (*uuid.UUID)(nil), (*string)(nil), (*time.Time)(nil))

	mock.ExpectQuery("SELECT .* FROM group_invites WHERE code = .* OR spoken_code = .*").
		WithArgs("OLD-CODE").
		WillReturnRows(rows)

	invite, err := repo.GetInviteByCode(context.Background(), "OLD-CODE")
	require.NoError(t, err)
	assert.Nil(t, invite.CreatedBy)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetInviteByCode_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	mock.ExpectQuery("SELECT .* FROM group_invites WHERE code = .* OR spoken_code = .*").
		WithArgs("missing").
		WillReturnError(pgx.ErrNoRows)

	invite, err := repo.GetInviteByCode(context.Background(), "missing")
	require.Error(t, err)
	assert.Nil(t, invite)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_CreatePendingClaim(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	claim := &models.PendingClaim{
		GroupID:   fixedUUID(),
		Code:      "claim123",
		ExpiresAt: fixedTime(),
	}

	mock.ExpectExec("INSERT INTO pending_claims").
		WithArgs(pgxmock.AnyArg(), claim.GroupID, claim.Code, claim.ExpiresAt, pgxmock.AnyArg(), pgxmock.AnyArg()).
		WillReturnResult(pgxmock.NewResult("INSERT", 1))

	err := repo.CreatePendingClaim(context.Background(), claim)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetPendingClaimByCode(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	id := fixedUUID()
	rows := pgxmock.NewRows([]string{"id", "group_id", "code", "expires_at", "claimed_by", "claimed_at"}).
		AddRow(id, fixedUUID(), "claim123", fixedTime(), nil, nil)

	mock.ExpectQuery("SELECT .* FROM pending_claims WHERE code = .*").
		WithArgs("claim123").
		WillReturnRows(rows)

	claim, err := repo.GetPendingClaimByCode(context.Background(), "claim123")
	require.NoError(t, err)
	assert.Equal(t, "claim123", claim.Code)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetPendingClaimByCode_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)

	mock.ExpectQuery("SELECT .* FROM pending_claims WHERE code = .*").
		WithArgs("missing").
		WillReturnError(pgx.ErrNoRows)

	claim, err := repo.GetPendingClaimByCode(context.Background(), "missing")
	require.Error(t, err)
	assert.Nil(t, claim)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_DeletePendingClaim(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM pending_claims WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))

	err := repo.DeletePendingClaim(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_ListMembershipsByGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	gid := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "user_id", "role", "joined_at"}).
		AddRow(fixedUUID(), gid, fixedUUID(), "member", fixedTime()).
		AddRow(fixedUUID(), gid, fixedUUID(), "admin", fixedTime())

	mock.ExpectQuery("SELECT .* FROM group_memberships WHERE group_id = .*").
		WithArgs(gid).
		WillReturnRows(rows)

	memberships, err := repo.ListMembershipsByGroup(context.Background(), gid)
	require.NoError(t, err)
	assert.Len(t, memberships, 2)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_ListPendingClaimsByGroup(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	gid := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "code", "expires_at", "claimed_by", "claimed_at"}).
		AddRow(fixedUUID(), gid, "claim1", fixedTime(), nil, nil)

	mock.ExpectQuery("SELECT .* FROM pending_claims WHERE group_id = .*").
		WithArgs(gid).
		WillReturnRows(rows)

	claims, err := repo.ListPendingClaimsByGroup(context.Background(), gid)
	require.NoError(t, err)
	assert.Len(t, claims, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestGroupRepository_GetPendingClaimByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "code", "expires_at", "claimed_by", "claimed_at"}).
		AddRow(id, fixedUUID(), "claim1", fixedTime(), nil, nil)

	mock.ExpectQuery("SELECT .* FROM pending_claims WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	claim, err := repo.GetPendingClaimByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, claim.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

// Notification emails only go to confirmed addresses: an account may use the
// app for a while before confirming, but nothing other than the verification
// code is mailed to an address nobody has proven.
func TestGroupRepository_ListMemberEmailsByGroup_ConfirmedOnly(t *testing.T) {
	mock := newMockDB(t)
	repo := NewGroupRepository(mock)
	groupID := fixedUUID()
	memberID := uuid.New()

	mock.ExpectQuery(`(?s)FROM group_memberships gm.*AND u\.is_verified`).
		WithArgs(groupID).
		WillReturnRows(pgxmock.NewRows([]string{"user_id", "email", "language"}).AddRow(memberID, "member@example.com", "de"))

	emails, err := repo.ListMemberEmailsByGroup(context.Background(), groupID)
	require.NoError(t, err)
	assert.Equal(t, map[uuid.UUID]models.MemberEmail{memberID: {Email: "member@example.com", Language: "de"}}, emails)
	assert.NoError(t, mock.ExpectationsWereMet())
}
