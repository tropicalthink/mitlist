package mocks

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/stretchr/testify/mock"
)

// MockGroupRepo is a mock implementation of repositories.GroupRepo.
type MockGroupRepo struct {
	mock.Mock
}

func (m *MockGroupRepo) WithTx(ctx context.Context, fn func(txRepo repositories.GroupRepo) error) error {
	args := m.Called(ctx, mock.Anything)
	if args.Error(0) != nil {
		return args.Error(0)
	}
	return fn(m)
}

// CreateHousehold is an expected CreateGroup and CreateMembership.
func (m *MockGroupRepo) CreateHousehold(ctx context.Context, group *models.Group, first *models.GroupMembership) error {
	if err := m.CreateGroup(ctx, group); err != nil {
		return err
	}
	first.GroupID = group.ID
	return m.CreateMembership(ctx, first)
}

// SaveGroup is an expected UpdateGroup, and what goes with it.
func (m *MockGroupRepo) SaveGroup(ctx context.Context, group *models.Group, with repositories.GroupEdit) error {
	if with.NewCurrency != nil {
		if recorded, err := m.HasMoneyRecords(ctx, group.ID); err != nil {
			return err
		} else if recorded {
			return with.NewCurrency
		}
	}
	if err := m.UpdateGroup(ctx, group); err != nil {
		return err
	}
	if with.TimeZone != nil {
		if err := m.SetTimeZone(ctx, group.ID, *with.TimeZone); err != nil {
			return err
		}
	}
	if with.News != nil {
		return m.RecordHouseholdChange(ctx, *with.News)
	}
	return nil
}

func (m *MockGroupRepo) LockGroup(ctx context.Context, groupID uuid.UUID) error {
	args := m.Called(ctx, groupID)
	return args.Error(0)
}

func (m *MockGroupRepo) CreateGroup(ctx context.Context, group *models.Group) error {
	args := m.Called(ctx, group)
	return args.Error(0)
}

func (m *MockGroupRepo) GetGroupByID(ctx context.Context, id uuid.UUID) (*models.Group, error) {
	args := m.Called(ctx, id)
	if g := args.Get(0); g != nil {
		return g.(*models.Group), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) GetGroupByIDForUser(ctx context.Context, id, userID uuid.UUID) (*models.Group, error) {
	args := m.Called(ctx, id, userID)
	if g := args.Get(0); g != nil {
		return g.(*models.Group), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) ListGroupsByUser(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Group, error) {
	args := m.Called(ctx, userID, limit, offset)
	if g := args.Get(0); g != nil {
		return g.([]models.Group), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) UpdateGroup(ctx context.Context, group *models.Group) error {
	args := m.Called(ctx, group)
	return args.Error(0)
}

func (m *MockGroupRepo) SetTimeZone(ctx context.Context, groupID uuid.UUID, zone string) error {
	args := m.Called(ctx, groupID, zone)
	return args.Error(0)
}

// HouseholdTimeZone answers UTC unless a test sets an expectation for it, so
// tests that never think about time zones need not.
func (m *MockGroupRepo) HouseholdTimeZone(ctx context.Context, groupID uuid.UUID) (string, error) {
	for _, call := range m.ExpectedCalls {
		if call.Method == "HouseholdTimeZone" {
			args := m.Called(ctx, groupID)
			return args.String(0), args.Error(1)
		}
	}
	return "UTC", nil
}

func (m *MockGroupRepo) HasMoneyRecords(ctx context.Context, groupID uuid.UUID) (bool, error) {
	args := m.Called(ctx, groupID)
	return args.Bool(0), args.Error(1)
}

func (m *MockGroupRepo) DeleteGroup(ctx context.Context, id uuid.UUID) ([]string, error) {
	args := m.Called(ctx, id)
	keys, _ := args.Get(0).([]string)
	return keys, args.Error(1)
}

func (m *MockGroupRepo) CreateMembership(ctx context.Context, membership *models.GroupMembership) error {
	args := m.Called(ctx, membership)
	return args.Error(0)
}

func (m *MockGroupRepo) GetMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error) {
	args := m.Called(ctx, groupID, userID)
	if mm := args.Get(0); mm != nil {
		return mm.(*models.GroupMembership), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) UpdateMembership(ctx context.Context, membership *models.GroupMembership) error {
	args := m.Called(ctx, membership)
	return args.Error(0)
}

func (m *MockGroupRepo) EndMembership(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockGroupRepo) SetMemberStay(ctx context.Context, groupID, userID uuid.UUID, leavesOn *time.Time) error {
	args := m.Called(ctx, groupID, userID, leavesOn)
	return args.Error(0)
}

func (m *MockGroupRepo) ExpireInvites(ctx context.Context, groupID uuid.UUID) error {
	args := m.Called(ctx, groupID)
	return args.Error(0)
}

func (m *MockGroupRepo) CreateInvite(ctx context.Context, invite *models.GroupInvite) error {
	args := m.Called(ctx, invite)
	return args.Error(0)
}

func (m *MockGroupRepo) GetInviteByCode(ctx context.Context, code string) (*models.GroupInvite, error) {
	args := m.Called(ctx, code)
	if i := args.Get(0); i != nil {
		return i.(*models.GroupInvite), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) NewestOpenListID(ctx context.Context, groupID uuid.UUID) (*uuid.UUID, error) {
	args := m.Called(ctx, groupID)
	if id := args.Get(0); id != nil {
		return id.(*uuid.UUID), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) ListMembershipsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMembership, error) {
	args := m.Called(ctx, groupID)
	if mm := args.Get(0); mm != nil {
		return mm.([]models.GroupMembership), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) ListMemberProfilesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMemberProfile, error) {
	args := m.Called(ctx, groupID)
	if profiles := args.Get(0); profiles != nil {
		return profiles.([]models.GroupMemberProfile), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) ListMemberEmailsByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]models.MemberEmail, error) {
	args := m.Called(ctx, groupID)
	if em := args.Get(0); em != nil {
		return em.(map[uuid.UUID]models.MemberEmail), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) ListMemberStanding(ctx context.Context, groupID uuid.UUID) ([]models.MemberStanding, error) {
	args := m.Called(ctx, groupID)
	if s := args.Get(0); s != nil {
		return s.([]models.MemberStanding), args.Error(1)
	}
	return nil, args.Error(1)
}

// GetPastMembership answers "never lived there" unless a test sets an
// expectation for it, so tests of refusals to outsiders need not.
func (m *MockGroupRepo) GetPastMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.PastMembership, error) {
	if !m.expects("GetPastMembership") {
		return nil, pgx.ErrNoRows
	}
	args := m.Called(ctx, groupID, userID)
	if p := args.Get(0); p != nil {
		return p.(*models.PastMembership), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) RemoveMembership(ctx context.Context, id, removedBy uuid.UUID) error {
	args := m.Called(ctx, id, removedBy)
	return args.Error(0)
}

func (m *MockGroupRepo) RestoreMembership(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockGroupRepo) AskMovedOut(ctx context.Context, groupID, userID, askedBy uuid.UUID, leavesOn time.Time) error {
	args := m.Called(ctx, groupID, userID, askedBy, leavesOn)
	return args.Error(0)
}

func (m *MockGroupRepo) EndMovedOutAsk(ctx context.Context, groupID, userID uuid.UUID, contested bool) error {
	args := m.Called(ctx, groupID, userID, contested)
	return args.Error(0)
}

// RecordHouseholdChange records nothing unless a test sets an expectation
// for it, so tests that do not look at the feed need not.
func (m *MockGroupRepo) RecordHouseholdChange(ctx context.Context, c models.HouseholdChange) error {
	if !m.expects("RecordHouseholdChange") {
		return nil
	}
	args := m.Called(ctx, c)
	return args.Error(0)
}

func (m *MockGroupRepo) ListFormerHouseholds(ctx context.Context, userID uuid.UUID) ([]models.FormerHousehold, error) {
	args := m.Called(ctx, userID)
	if h := args.Get(0); h != nil {
		return h.([]models.FormerHousehold), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) ListMoneyPeople(ctx context.Context, groupID, userID uuid.UUID) ([]models.MoneyPerson, error) {
	args := m.Called(ctx, groupID, userID)
	if p := args.Get(0); p != nil {
		return p.([]models.MoneyPerson), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockGroupRepo) expects(method string) bool {
	for _, call := range m.ExpectedCalls {
		if call.Method == method {
			return true
		}
	}
	return false
}
