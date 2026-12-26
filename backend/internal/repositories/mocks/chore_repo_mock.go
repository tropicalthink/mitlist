package mocks

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/stretchr/testify/mock"
)

// MockChoreRepo is a mock implementation of repositories.ChoreRepo.
type MockChoreRepo struct {
	mock.Mock
}

func (m *MockChoreRepo) CreateChore(ctx context.Context, chore *models.Chore) error {
	args := m.Called(ctx, chore)
	return args.Error(0)
}

func (m *MockChoreRepo) GetChoreByID(ctx context.Context, id uuid.UUID) (*models.Chore, error) {
	args := m.Called(ctx, id)
	if c := args.Get(0); c != nil {
		return c.(*models.Chore), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) ListChoresByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Chore, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if c := args.Get(0); c != nil {
		return c.([]models.Chore), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) ListCurrentChoresByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.CurrentChore, string, error) {
	args := m.Called(ctx, groupID, limit, offset)
	if c := args.Get(0); c != nil {
		return c.([]models.CurrentChore), args.String(1), args.Error(2)
	}
	return nil, args.String(1), args.Error(2)
}

func (m *MockChoreRepo) GetChoreStats(ctx context.Context, choreID uuid.UUID) (*models.ChoreStats, error) {
	args := m.Called(ctx, choreID)
	if s := args.Get(0); s != nil {
		return s.(*models.ChoreStats), args.Error(1)
	}
	return nil, args.Error(1)
}

// RotationOf answers from an expectation when a test set one; without one the
// household has no history and nobody is away, so tests that are not about
// fairness need not describe it.
func (m *MockChoreRepo) RotationOf(ctx context.Context, groupID uuid.UUID) (*choreschedule.Household, error) {
	return m.rotation("RotationOf", ctx, groupID)
}

// RotationOfChore is as RotationOf.
func (m *MockChoreRepo) RotationOfChore(ctx context.Context, choreID uuid.UUID) (*choreschedule.Household, error) {
	return m.rotation("RotationOfChore", ctx, choreID)
}

func (m *MockChoreRepo) rotation(method string, ctx context.Context, id uuid.UUID) (*choreschedule.Household, error) {
	for _, call := range m.ExpectedCalls {
		if call.Method == method {
			args := m.MethodCalled(method, ctx, id)
			household, _ := args.Get(0).(*choreschedule.Household)
			return household, args.Error(1)
		}
	}
	return &choreschedule.Household{Zone: "UTC"}, nil
}

func (m *MockChoreRepo) ListEndedAwayOf(ctx context.Context, groupID, userID uuid.UUID, from, today time.Time) ([]models.MemberAway, error) {
	args := m.Called(ctx, groupID, userID, from, today)
	away, _ := args.Get(0).([]models.MemberAway)
	return away, args.Error(1)
}

func (m *MockChoreRepo) ListMemberAway(ctx context.Context, groupID uuid.UUID, from time.Time) ([]models.MemberAway, error) {
	args := m.Called(ctx, groupID, from)
	away, _ := args.Get(0).([]models.MemberAway)
	return away, args.Error(1)
}

// ListAbsences answers from an expectation when a test set one; without one
// everyone is there, as in RotationOf.
func (m *MockChoreRepo) ListAbsences(ctx context.Context, groupID uuid.UUID, from time.Time) (map[uuid.UUID][]choreschedule.DateRange, error) {
	for _, call := range m.ExpectedCalls {
		if call.Method == "ListAbsences" {
			args := m.Called(ctx, groupID, from)
			absences, _ := args.Get(0).(map[uuid.UUID][]choreschedule.DateRange)
			return absences, args.Error(1)
		}
	}
	return nil, nil
}

// SetMemberAway answers with the chores whose turn pick passes on, of the held
// turns a test's expectation returns.
func (m *MockChoreRepo) SetMemberAway(ctx context.Context, groupID, userID uuid.UUID, days choreschedule.DateRange, news models.HouseholdChange, pick repositories.PickTurns) (chores []uuid.UUID, err error) {
	args := m.Called(ctx, groupID, userID, days)
	held, _ := args.Get(0).([]repositories.HeldTurn)
	passed, err := pick(held, &choreschedule.Household{Zone: "UTC"})
	if err != nil {
		return nil, err
	}
	for _, p := range passed {
		chores = append(chores, p.Chore)
	}
	return chores, args.Error(1)
}

func (m *MockChoreRepo) ClearMemberAway(ctx context.Context, groupID, userID uuid.UUID) error {
	return m.Called(ctx, groupID, userID).Error(0)
}

func (m *MockChoreRepo) GetChoreLoadByGroup(ctx context.Context, groupID uuid.UUID, since time.Time) ([]models.ChoreLoadEntry, error) {
	args := m.Called(ctx, groupID, since)
	if e := args.Get(0); e != nil {
		return e.([]models.ChoreLoadEntry), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) UpdateChore(ctx context.Context, chore *models.Chore) error {
	args := m.Called(ctx, chore)
	return args.Error(0)
}

func (m *MockChoreRepo) DeleteChore(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockChoreRepo) SaveNewChore(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState, first *models.ChoreAssignment) error {
	return m.Called(ctx, chore, state, first).Error(0)
}

func (m *MockChoreRepo) GetRotationState(ctx context.Context, choreID uuid.UUID) (*models.ChoreRotationState, error) {
	args := m.Called(ctx, choreID)
	if s := args.Get(0); s != nil {
		return s.(*models.ChoreRotationState), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) GetRotationStatesByChoreIDs(ctx context.Context, choreIDs []uuid.UUID) ([]models.ChoreRotationState, error) {
	args := m.Called(ctx, choreIDs)
	if s := args.Get(0); s != nil {
		return s.([]models.ChoreRotationState), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) BulkUpdateRotationStates(ctx context.Context, states []models.ChoreRotationState) error {
	args := m.Called(ctx, states)
	return args.Error(0)
}

func (m *MockChoreRepo) GiveTurn(ctx context.Context, state *models.ChoreRotationState, turn *models.ChoreAssignment) error {
	return m.Called(ctx, state, turn).Error(0)
}

func (m *MockChoreRepo) RecordExecution(ctx context.Context, turn *models.ChoreAssignment, completion *models.ChoreCompletion) error {
	return m.Called(ctx, turn, completion).Error(0)
}

func (m *MockChoreRepo) ListAssignments(ctx context.Context, choreID uuid.UUID, limit, offset int) ([]models.ChoreAssignment, error) {
	args := m.Called(ctx, choreID, limit, offset)
	if a := args.Get(0); a != nil {
		return a.([]models.ChoreAssignment), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) UpdateAssignment(ctx context.Context, assignment *models.ChoreAssignment, change *models.ChoreTurnChange) error {
	return m.Called(ctx, assignment, change).Error(0)
}

func (m *MockChoreRepo) HandTurnOn(ctx context.Context, assignment *models.ChoreAssignment, state *models.ChoreRotationState, change *models.ChoreTurnChange) error {
	return m.Called(ctx, assignment, state, change).Error(0)
}

func (m *MockChoreRepo) UndoTurn(ctx context.Context, finished, successor *models.ChoreAssignment, state *models.ChoreRotationState) error {
	return m.Called(ctx, finished, successor, state).Error(0)
}

func (m *MockChoreRepo) CompleteAssignmentAndAdvance(ctx context.Context, assignmentID uuid.UUID, status string, completedAt time.Time, skipReason *string, completion *models.ChoreCompletion, nextState *models.ChoreRotationState, nextAssignment *models.ChoreAssignment, change *models.ChoreTurnChange) (bool, error) {
	args := m.Called(ctx, assignmentID, status, completedAt, skipReason, completion, nextState, nextAssignment)
	return args.Bool(0), args.Error(1)
}

func (m *MockChoreRepo) DeleteAssignment(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockChoreRepo) GetPendingAssignmentByChore(ctx context.Context, choreID uuid.UUID) (*models.ChoreAssignment, error) {
	args := m.Called(ctx, choreID)
	if a := args.Get(0); a != nil {
		return a.(*models.ChoreAssignment), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) ListDueAssignmentsByGroup(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.ChoreAssignment, error) {
	args := m.Called(ctx, groupID, from, to)
	if a := args.Get(0); a != nil {
		return a.([]models.ChoreAssignment), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) CreateSubtask(ctx context.Context, subtask *models.ChoreSubtask) error {
	args := m.Called(ctx, subtask)
	return args.Error(0)
}

func (m *MockChoreRepo) GetSubtaskByID(ctx context.Context, id uuid.UUID) (*models.ChoreSubtask, error) {
	args := m.Called(ctx, id)
	if s := args.Get(0); s != nil {
		return s.(*models.ChoreSubtask), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) ListSubtasksByChore(ctx context.Context, choreID uuid.UUID) ([]models.ChoreSubtask, error) {
	args := m.Called(ctx, choreID)
	if s := args.Get(0); s != nil {
		return s.([]models.ChoreSubtask), args.Error(1)
	}
	return nil, args.Error(1)
}

func (m *MockChoreRepo) UpdateSubtask(ctx context.Context, id uuid.UUID, changes models.SubtaskChanges) (*models.ChoreSubtask, error) {
	args := m.Called(ctx, id, changes)
	subtask, _ := args.Get(0).(*models.ChoreSubtask)
	return subtask, args.Error(1)
}

func (m *MockChoreRepo) TakeBackExecution(ctx context.Context, id uuid.UUID) error {
	return m.Called(ctx, id).Error(0)
}

func (m *MockChoreRepo) GetTurnOf(ctx context.Context, choreID, turnID uuid.UUID) (*models.ChoreAssignment, error) {
	args := m.Called(ctx, choreID, turnID)
	turn, _ := args.Get(0).(*models.ChoreAssignment)
	return turn, args.Error(1)
}

func (m *MockChoreRepo) GiveThanks(ctx context.Context, choreID, turnID, from uuid.UUID) error {
	return m.Called(ctx, choreID, turnID, from).Error(0)
}

func (m *MockChoreRepo) TakeThanksBack(ctx context.Context, turnID, from uuid.UUID) error {
	return m.Called(ctx, turnID, from).Error(0)
}

func (m *MockChoreRepo) DeleteSubtask(ctx context.Context, id uuid.UUID) error {
	args := m.Called(ctx, id)
	return args.Error(0)
}

func (m *MockChoreRepo) WhereaboutsOfChore(ctx context.Context, choreID uuid.UUID, from time.Time) (string, map[uuid.UUID][]choreschedule.DateRange, error) {
	args := m.Called(ctx, choreID, from)
	absences, _ := args.Get(1).(map[uuid.UUID][]choreschedule.DateRange)
	return args.String(0), absences, args.Error(2)
}

func (m *MockChoreRepo) GetChoreOfSubtask(ctx context.Context, subtaskID uuid.UUID) (*models.Chore, error) {
	args := m.Called(ctx, subtaskID)
	chore, _ := args.Get(0).(*models.Chore)
	return chore, args.Error(1)
}

func (m *MockChoreRepo) ReorderSubtasks(ctx context.Context, choreID uuid.UUID, ids []uuid.UUID) error {
	return m.Called(ctx, choreID, ids).Error(0)
}
