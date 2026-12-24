package services

import (
	"context"
	"errors"
	"fmt"
	"math"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ChoreService provides business logic for chores and deterministic rotation.
type ChoreService struct {
	choreRepo        repositories.ChoreRepo
	groupRepo        repositories.GroupRepo
	listRepo         repositories.ListRepo
	hub              *sse.Hub              // optional; nil disables SSE broadcasts
	resolveCanonical CanonicalNameResolver // optional; nil keeps supplies unlinked
	turnLog          ChoreTurnLog          // optional; nil keeps turn changes out of the feed
}

// ChoreTurnLog keeps a chore turn skipped, rescheduled or handed on for
// the household feed.
type ChoreTurnLog interface {
	RecordChoreTurnChange(ctx context.Context, c models.ChoreTurnChange) error
}

// SetTurnLog makes skipped, rescheduled and handed-on turns household news.
func (s *ChoreService) SetTurnLog(l ChoreTurnLog) { s.turnLog = l }

// recordTurnChange tells the feed about a turn change that has happened.
// Best effort: the change stands, only its line would be missing.
func (s *ChoreService) recordTurnChange(ctx context.Context, c models.ChoreTurnChange) {
	if s.turnLog == nil {
		return
	}
	if err := s.turnLog.RecordChoreTurnChange(ctx, c); err != nil {
		log.Warn().Err(err).Str("chore_id", c.ChoreID.String()).Msg("record chore turn change")
	}
}

// NewChoreService creates a new ChoreService.
func NewChoreService(choreRepo repositories.ChoreRepo, groupRepo repositories.GroupRepo, listRepo repositories.ListRepo) *ChoreService {
	return &ChoreService{
		choreRepo: choreRepo,
		groupRepo: groupRepo,
		listRepo:  listRepo,
	}
}

// SetHub injects the SSE hub for real-time event broadcasts.
func (s *ChoreService) SetHub(h *sse.Hub) { s.hub = h }

// SetCanonicalNameResolver enables immediate grocery linking when chore
// supplies are copied into a shopping list.
func (s *ChoreService) SetCanonicalNameResolver(resolve CanonicalNameResolver) {
	s.resolveCanonical = resolve
}

// publishChore emits an SSE event for a chore state change.
func (s *ChoreService) publishChore(eventType string, groupID, choreID uuid.UUID) {
	publishDomainEvent(s.hub, eventType, groupID, map[string]string{"chore_id": choreID.String()})
}

func (s *ChoreService) requireActiveVerifiedUser(u *models.User) error {
	if u == nil {
		return api.ErrUnauthorized
	}
	if !u.IsActive || !u.IsVerified {
		return &api.PermissionDeniedError{Message: "user is not active or verified"}
	}
	return nil
}

func (s *ChoreService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) error {
	return requireGroupMember(ctx, s.groupRepo, groupID, userID)
}

// CreateChore creates a new chore, initializes deterministic rotation state, and creates the first assignment.
func (s *ChoreService) CreateChore(ctx context.Context, user *models.User, chore *models.Chore) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	// Any member can file a chore, as with lists and expenses: the app offers
	// the add button to the whole household, and the rotation the chore joins
	// belongs to the household, not to whoever administers it.
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	if chore.Name == "" {
		return &api.ValidationError{Field: "name", Message: "chore name is required"}
	}
	chore.Frequency = choreschedule.NormalizeFrequency(chore.Frequency)
	chore.RotationType = choreschedule.NormalizeRotationType(chore.RotationType, chore.Frequency)
	normalizeChoreDefaults(chore)
	if err := s.checkChoreInput(ctx, chore, nil); err != nil {
		return err
	}

	if done, err := createOnce(ctx, "chore", &chore.ID, func(id uuid.UUID) error {
		made, err := s.choreRepo.GetChoreByID(ctx, id)
		if err == nil {
			*chore = *made
			s.publishChore("chore:created", chore.GroupID, chore.ID)
		}
		return err
	}); done || err != nil {
		return err
	}
	// A chore saved without its rotation could never be ticked off, so the
	// two and the first turn are saved together.
	if repo, ok := s.choreRepo.(interface {
		InTx(context.Context, func(repositories.ChoreRepo) error) error
	}); ok {
		if err := repo.InTx(ctx, func(tx repositories.ChoreRepo) error {
			within := *s
			within.choreRepo = tx
			return within.saveNewChore(ctx, chore)
		}); err != nil {
			return err
		}
	} else if err := s.saveNewChore(ctx, chore); err != nil {
		return err
	}
	s.publishChore("chore:created", chore.GroupID, chore.ID)

	return nil
}

// saveNewChore saves a checked chore, its rotation and its first turn.
func (s *ChoreService) saveNewChore(ctx context.Context, chore *models.Chore) error {
	if err := s.choreRepo.CreateChore(ctx, chore); err != nil {
		return fmt.Errorf("failed to create chore: %w", err)
	}

	members, err := s.groupRepo.ListMembershipsByGroup(ctx, chore.GroupID)
	if err != nil {
		return fmt.Errorf("failed to list group members: %w", err)
	}

	memberOrder := rotationMembers(members, chore.AssignmentConfig)

	state := &models.ChoreRotationState{
		ChoreID:      chore.ID,
		MemberOrder:  memberOrder,
		CurrentIndex: s.lightestStart(ctx, chore, memberOrder),
	}
	if err := s.choreRepo.CreateRotationState(ctx, state); err != nil {
		return fmt.Errorf("failed to create rotation state: %w", err)
	}

	if len(memberOrder) > 0 && chore.AssignmentType != "no-assignment" {
		if err := s.createAssignmentForCurrentIndex(ctx, chore, state); err != nil {
			return fmt.Errorf("failed to create initial assignment: %w", err)
		}
		state.CurrentIndex = (state.CurrentIndex + 1) % len(memberOrder)
		if err := s.choreRepo.UpdateRotationState(ctx, state); err != nil {
			return fmt.Errorf("failed to advance initial rotation state: %w", err)
		}
	}
	return nil
}

// lightestStart is where a new chore's rotation starts: with whoever holds
// the least open work in the household (their open turns' effort), the
// earlier in [order] on a tie, so chores set up together are shared out
// rather than all starting with the first member. Someone away on the first
// turn's day is passed over. Best-effort: a failed read starts at the first
// member home.
func (s *ChoreService) lightestStart(ctx context.Context, chore *models.Chore, order []uuid.UUID) int {
	if len(order) < 2 {
		return 0
	}
	var away map[uuid.UUID]bool
	if now, err := s.householdNow(ctx, chore.GroupID); err == nil {
		if ledger, err := s.choreRepo.RotationContext(ctx, chore.GroupID, now); err == nil {
			away = ledger.AwayOn(dueDay(now, chore))
		}
	}
	open, _ := s.choreRepo.OpenTurnPointsByMember(ctx, chore.GroupID)
	start := -1
	for i, id := range order {
		if away[id] {
			continue
		}
		if start < 0 || open[id] < open[order[start]] {
			start = i
		}
	}
	return max(start, 0)
}

// dueDay is when a turn of the chore handed out at [now] is due, in the
// household's time zone.
func dueDay(now time.Time, chore *models.Chore) time.Time {
	if due := nextDue(now, chore); due != nil {
		return due.In(now.Location())
	}
	return now
}

// choreEffort is the chore's effort, or the default when nobody said.
func choreEffort(chore *models.Chore) int {
	if chore.Effort == nil {
		return choreschedule.DefaultEffort
	}
	return *chore.Effort
}

// GetChore retrieves a chore by ID.
func (s *ChoreService) GetChore(ctx context.Context, user *models.User, choreID uuid.UUID) (*models.Chore, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return nil, fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return nil, err
	}
	return chore, nil
}

// GetChoreDetails returns a Grocy-style detail payload with current assignment and history stats.
func (s *ChoreService) GetChoreDetails(ctx context.Context, user *models.User, choreID uuid.UUID, dueSoonDays int) (*models.ChoreDetails, error) {
	chore, err := s.GetChore(ctx, user, choreID)
	if err != nil {
		return nil, err
	}

	var (
		pending     *models.ChoreAssignment
		assignments []models.ChoreAssignment
		stats       *models.ChoreStats
		now         time.Time
		state       *models.ChoreRotationState
		absences    map[uuid.UUID][]choreschedule.DateRange
		noNext      error
	)
	err = trip.Together(ctx,
		func(ctx context.Context) (err error) {
			pending, err = s.choreRepo.GetPendingAssignmentByChore(ctx, choreID)
			if errors.Is(err, pgx.ErrNoRows) {
				pending = nil
				return nil
			}
			if err != nil {
				return fmt.Errorf("failed to get pending assignment: %w", err)
			}
			return nil
		},
		func(ctx context.Context) (err error) {
			if assignments, err = s.choreRepo.ListAssignments(ctx, choreID, 100, 0); err != nil {
				return fmt.Errorf("failed to list assignments: %w", err)
			}
			return nil
		},
		func(ctx context.Context) (err error) {
			stats, err = s.choreRepo.GetChoreStats(ctx, choreID)
			return err
		},
		func(ctx context.Context) (err error) {
			now, err = s.householdNow(ctx, chore.GroupID)
			return err
		},
		// Best-effort, like the dashboard listing: a failed read leaves the
		// "next up" affordance empty rather than failing the details.
		func(ctx context.Context) error {
			if isSequentialAssignment(chore.AssignmentType) {
				var err error
				if state, err = s.choreRepo.GetRotationState(ctx, choreID); err != nil {
					state = nil
				}
			}
			return nil
		},
		func(ctx context.Context) error {
			if isSequentialAssignment(chore.AssignmentType) {
				absences, noNext = s.choreRepo.ListAbsences(ctx, chore.GroupID, anyToday())
			}
			return nil
		})
	if err != nil {
		return nil, err
	}
	var last *models.ChoreAssignment
	for i := range assignments {
		if assignments[i].Status != "pending" {
			last = &assignments[i]
			break
		}
	}

	var nextAssignee *uuid.UUID
	if pending != nil && state != nil && noNext == nil {
		nextAssignee = nextUp(chore, state, pending, notOver(absences, now), now)
	}
	return &models.ChoreDetails{
		Chore:              *chore,
		PendingAssignment:  pending,
		LastAssignment:     last,
		Stats:              *stats,
		DueStatus:          dueStatus(pending, chore.TrackDateOnly, now, dueSoonDays),
		AssignedToMe:       pending != nil && pending.UserID == user.ID,
		NextAssigneeUserID: nextAssignee,
	}, nil
}

// ListChores returns all chores for a group.
func (s *ChoreService) ListChores(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset int) ([]models.Chore, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	return s.choreRepo.ListChoresByGroup(ctx, groupID, limit, offset)
}

// ListCurrentChores returns chores with pending/last assignments and due-state metadata.
// GetChoreLoad returns per-member completion counts for a group over the last
// `days` days (clamped to a sane range), for the fairness view.
func (s *ChoreService) GetChoreLoad(ctx context.Context, user *models.User, groupID uuid.UUID, days int) ([]models.ChoreLoadEntry, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	if days <= 0 {
		days = 30
	}
	if days > 365 {
		days = 365
	}
	since := time.Now().UTC().AddDate(0, 0, -days)
	return s.choreRepo.GetChoreLoadByGroup(ctx, groupID, since)
}

func (s *ChoreService) ListCurrentChores(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset, dueSoonDays int) ([]models.CurrentChore, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	var (
		current []models.CurrentChore
		zone    string
		order   rotations
	)
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			current, zone, err = s.choreRepo.ListCurrentChoresByGroup(ctx, groupID, limit, offset)
			return err
		},
		func(ctx context.Context) error {
			order = s.rotationsOf(ctx, groupID)
			return nil
		})
	if err != nil {
		return nil, err
	}
	now := time.Now().In(householdtime.Location(zone))
	for i := range current {
		current[i].DueStatus = dueStatus(current[i].PendingAssignment, current[i].Chore.TrackDateOnly, now, dueSoonDays)
		current[i].AssignedToMe = current[i].PendingAssignment != nil && current[i].PendingAssignment.UserID == user.ID
	}
	s.fillNextAssignees(ctx, groupID, current, order, now)
	return current, nil
}

// rotations is what "who is next" is told from. asked is false where the
// repository cannot read it for a whole household at once.
type rotations struct {
	asked    bool
	states   []models.ChoreRotationState
	absences map[uuid.UUID][]choreschedule.DateRange
	err      error
}

type rotationReader interface {
	GetRotationStatesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ChoreRotationState, error)
}

func (s *ChoreService) rotationsOf(ctx context.Context, groupID uuid.UUID) rotations {
	reader, ok := s.choreRepo.(rotationReader)
	if !ok {
		return rotations{}
	}
	r := rotations{asked: true}
	r.err = trip.Together(ctx,
		func(ctx context.Context) (err error) {
			r.states, err = reader.GetRotationStatesByGroup(ctx, groupID)
			return err
		},
		func(ctx context.Context) (err error) {
			r.absences, err = s.choreRepo.ListAbsences(ctx, groupID, anyToday())
			return err
		})
	return r
}

// anyToday is a day no household's today is before: absences are read from it
// before the household's time zone is known, and those over by its own today
// are left out again (notOver).
func anyToday() time.Time { return time.Now().UTC().AddDate(0, 0, -1) }

func notOver(absences map[uuid.UUID][]choreschedule.DateRange, now time.Time) map[uuid.UUID][]choreschedule.DateRange {
	today := choreschedule.Day(now)
	out := make(map[uuid.UUID][]choreschedule.DateRange, len(absences))
	for id, ranges := range absences {
		for _, r := range ranges {
			if !r.End.Before(today) {
				out[id] = append(out[id], r)
			}
		}
	}
	return out
}

// fillNextAssignees annotates chores whose rotation is deterministic with the
// member who takes the turn after the pending one, so clients can render the
// rotation as shape ("you → Sam"). Best-effort: a failed read leaves the
// field empty rather than failing the listing.
func (s *ChoreService) fillNextAssignees(ctx context.Context, groupID uuid.UUID, current []models.CurrentChore, order rotations, now time.Time) {
	choreIDs := make([]uuid.UUID, 0, len(current))
	for i := range current {
		if current[i].PendingAssignment != nil && isSequentialAssignment(current[i].Chore.AssignmentType) {
			choreIDs = append(choreIDs, current[i].Chore.ID)
		}
	}
	if len(choreIDs) == 0 {
		return
	}
	if !order.asked {
		if order.states, order.err = s.choreRepo.GetRotationStatesByChoreIDs(ctx, choreIDs); order.err == nil {
			order.absences, order.err = s.choreRepo.ListAbsences(ctx, groupID, now)
		}
	}
	if order.err != nil {
		return // a wrong "next" is worse than none
	}
	states, absences := order.states, notOver(order.absences, now)
	stateByChoreID := make(map[uuid.UUID]models.ChoreRotationState, len(states))
	for _, state := range states {
		stateByChoreID[state.ChoreID] = state
	}
	for i := range current {
		if state, ok := stateByChoreID[current[i].Chore.ID]; ok {
			current[i].NextAssigneeUserID = nextUp(&current[i].Chore, &state, current[i].PendingAssignment, absences, now)
		}
	}
}

// nextUp is who takes the turn after the pending one when that is finished
// on time (or now, when it is late), passing over whoever is away on the new
// turn's day as pickAssignee will. Nil when that cannot be told.
func nextUp(chore *models.Chore, state *models.ChoreRotationState, pending *models.ChoreAssignment, absences map[uuid.UUID][]choreschedule.DateRange, now time.Time) *uuid.UUID {
	if pending == nil || state == nil || len(absences) == 0 {
		return nextSequentialAssignee(chore.AssignmentType, state, pending)
	}
	due := dueDay(nextTurnFrom(now, pending, now.Location()), chore)
	order := state.MemberOrder
	home := make([]uuid.UUID, 0, len(order))
	for step := range order {
		id := order[(max(state.CurrentIndex, 0)+step)%len(order)]
		if !slices.ContainsFunc(absences[id], func(r choreschedule.DateRange) bool { return r.Contains(due) }) {
			home = append(home, id)
		}
	}
	if len(home) == 0 || len(order) < 2 || !isSequentialAssignment(chore.AssignmentType) || home[0] == pending.UserID {
		return nil
	}
	return &home[0]
}

// nextSequentialAssignee returns who the turn passes to after the pending
// assignment, or nil when the rotation isn't deterministic or has no
// meaningful successor. The persisted index already points one past the
// pending assignee (see rotateAndAssign / CreateChore's initial advance).
func nextSequentialAssignee(assignmentType string, state *models.ChoreRotationState, pending *models.ChoreAssignment) *uuid.UUID {
	if pending == nil || state == nil || !isSequentialAssignment(assignmentType) {
		return nil
	}
	if len(state.MemberOrder) < 2 || state.CurrentIndex < 0 {
		return nil
	}
	next := state.MemberOrder[state.CurrentIndex%len(state.MemberOrder)]
	if next == pending.UserID {
		// Manual reassignment drift: a wrong "next" is worse than none.
		return nil
	}
	return &next
}

// isSequentialAssignment reports whether the next turn is predictable from the
// rotation state alone ("random" re-rolls, "who-least-did-first" depends on
// completion counts at rotation time, "no-assignment" has no turns).
func isSequentialAssignment(assignmentType string) bool {
	switch assignmentType {
	case "round-robin", "round_robin", "in-alphabetical-order", "alphabetical":
		return true
	}
	return false
}

// UpdateChore updates a chore's details.
func (s *ChoreService) UpdateChore(ctx context.Context, user *models.User, chore *models.Chore) (*models.Chore, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	existing, err := s.choreRepo.GetChoreByID(ctx, chore.ID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "chore", ID: chore.ID.String()}
		}
		return nil, fmt.Errorf("failed to get chore: %w", err)
	}
	// Any member can reshape a chore, as any member can file one: the chore
	// belongs to the household, and the app offers edit to everyone.
	if err := s.requireMembership(ctx, user.ID, existing.GroupID); err != nil {
		return nil, err
	}
	if chore.Name == "" {
		chore.Name = existing.Name
	}
	if chore.Description == nil {
		chore.Description = existing.Description
	}
	if chore.RotationType == "" {
		chore.RotationType = existing.RotationType
	}
	if chore.Frequency == "" {
		chore.Frequency = existing.Frequency
	}
	if chore.PeriodInterval == 0 {
		chore.PeriodInterval = existing.PeriodInterval
	}
	if chore.PeriodConfig == nil {
		chore.PeriodConfig = existing.PeriodConfig
	}
	if chore.StartDate == nil {
		chore.StartDate = existing.StartDate
	}
	if chore.AssignmentType == "" {
		chore.AssignmentType = existing.AssignmentType
	}
	if chore.AssignmentConfig == nil {
		chore.AssignmentConfig = existing.AssignmentConfig
	}
	if chore.Category == nil {
		chore.Category = existing.Category
	}
	if chore.Effort == nil {
		chore.Effort = existing.Effort
	}
	// A missing note or zone keeps what is there; an empty one clears it.
	if chore.Description != nil && strings.TrimSpace(*chore.Description) == "" {
		chore.Description = nil
	}
	if chore.Category != nil && strings.TrimSpace(*chore.Category) == "" {
		chore.Category = nil
	}
	if chore.Name == "" {
		return nil, &api.ValidationError{Field: "name", Message: "chore name is required"}
	}
	chore.GroupID = existing.GroupID
	chore.Frequency = choreschedule.NormalizeFrequency(chore.Frequency)
	chore.RotationType = choreschedule.NormalizeRotationType(chore.RotationType, chore.Frequency)
	normalizeChoreDefaults(chore)
	if err := s.checkChoreInput(ctx, chore, existing.AssignmentConfig); err != nil {
		return nil, err
	}
	if err := s.choreRepo.UpdateChore(ctx, chore); err != nil {
		return nil, fmt.Errorf("failed to update chore: %w", err)
	}
	// Who does the chore decides who its turns go to, as at creation.
	if !slices.Equal(existing.AssignmentConfig, chore.AssignmentConfig) {
		if err := s.RebuildMemberOrdersForGroup(ctx, chore.GroupID); err != nil {
			return nil, err
		}
	}
	if err := s.matchTurnsToAssignment(ctx, existing, chore); err != nil {
		return nil, err
	}
	s.publishChore("chore:updated", chore.GroupID, chore.ID)
	return chore, nil
}

// maxPeriodInterval bounds "every N periods": past any real chore, inside the
// INTEGER column.
const maxPeriodInterval = 1000

// checkChoreInput refuses a repeat interval the chore cannot have and an
// assignee who is not a member of the chore's household. Only people added
// by this write are checked: a member who left stays in an existing chore's
// list (their turns pass on) and must not block editing it.
func (s *ChoreService) checkChoreInput(ctx context.Context, chore *models.Chore, before []uuid.UUID) error {
	if chore.PeriodInterval < 0 || chore.PeriodInterval > maxPeriodInterval {
		return &api.ValidationError{Field: "period_interval", Message: fmt.Sprintf("period_interval must be between 1 and %d", maxPeriodInterval)}
	}
	if chore.Effort != nil && (*chore.Effort < 1 || *chore.Effort > 3) {
		return &api.ValidationError{Field: "effort", Message: "effort must be 1, 2 or 3"}
	}
	people := make([]uuid.UUID, 0, len(chore.AssignmentConfig))
	for _, id := range chore.AssignmentConfig {
		if containsUUID(before, id) {
			people = append(people, id)
			continue
		}
		// A guest who is another member now: their place is that member's.
		now, err := memberNamed(ctx, s.groupRepo, chore.GroupID, id)
		if now == id || !containsUUID(chore.AssignmentConfig, now) {
			people = append(people, now)
		}
		if err != nil {
			var denied *api.PermissionDeniedError
			if errors.As(err, &denied) {
				return &api.ValidationError{Field: "assignment_config", Message: "every assignee must be a member of the household"}
			}
			return err
		}
	}
	if chore.AssignmentConfig != nil {
		chore.AssignmentConfig = people
	}
	return nil
}

// matchTurnsToAssignment keeps a chore's turns in line with a change of who
// does it. Given to the household in turns, a chore that was anyone's gets
// its first turn, as at creation (without one, Done found no turn and did
// nothing). Made anyone's, its open turn goes: nobody's turn any more.
func (s *ChoreService) matchTurnsToAssignment(ctx context.Context, before, after *models.Chore) error {
	wasAnyones := before.AssignmentType == "no-assignment"
	isAnyones := after.AssignmentType == "no-assignment"
	if wasAnyones == isAnyones {
		return nil
	}
	pending, err := s.choreRepo.GetPendingAssignmentByChore(ctx, after.ID)
	if errors.Is(err, pgx.ErrNoRows) {
		pending = nil
	} else if err != nil {
		return fmt.Errorf("failed to get pending assignment: %w", err)
	}
	if isAnyones {
		if pending == nil {
			return nil
		}
		if err := s.choreRepo.DeleteAssignment(ctx, pending.ID); err != nil {
			return fmt.Errorf("failed to remove open turn: %w", err)
		}
		return nil
	}
	if pending != nil {
		return nil
	}
	state, err := s.choreRepo.GetRotationState(ctx, after.ID)
	if err != nil {
		return fmt.Errorf("failed to get rotation state: %w", err)
	}
	if len(state.MemberOrder) == 0 {
		return nil
	}
	if state.CurrentIndex >= len(state.MemberOrder) {
		state.CurrentIndex = 0
	}
	if err := s.createAssignmentForCurrentIndex(ctx, after, state); err != nil {
		return fmt.Errorf("failed to start turns: %w", err)
	}
	state.CurrentIndex = (state.CurrentIndex + 1) % len(state.MemberOrder)
	if err := s.choreRepo.UpdateRotationState(ctx, state); err != nil {
		return fmt.Errorf("failed to advance rotation state: %w", err)
	}
	return nil
}

// DeleteChore removes a chore and its rotation state / assignments.
func (s *ChoreService) DeleteChore(ctx context.Context, user *models.User, choreID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	// Members delete as freely as they create; the detail sheet offers delete
	// to everyone, so an admin-only rule surfaced as "permission denied".
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	if err := s.choreRepo.DeleteChore(ctx, choreID); err != nil {
		return err
	}
	s.publishChore("chore:deleted", chore.GroupID, chore.ID)
	return nil
}

// RotateChore manually advances the chore rotation and creates the next
// assignment. Any member may (D-82), as anyone may hand a turn on.
func (s *ChoreService) RotateChore(ctx context.Context, user *models.User, choreID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	if _, err := s.choreRepo.GetPendingAssignmentByChore(ctx, choreID); err == nil {
		return &api.ValidationError{Field: "pending_assignment", Message: "chore already has a pending assignment"}
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("failed to check pending assignment: %w", err)
	}

	state, err := s.choreRepo.GetRotationState(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "rotation state", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get rotation state: %w", err)
	}

	if err := s.rotateAndAssign(ctx, chore, state); err != nil {
		return err
	}
	s.publishChore("chore:rotated", chore.GroupID, chore.ID)
	return nil
}

// CompleteChore marks the current pending assignment as completed, records completion, and rotates.
func (s *ChoreService) CompleteChore(ctx context.Context, user *models.User, choreID uuid.UUID, notes *string) error {
	return s.CompleteChoreTurn(ctx, user, choreID, nil, nil, notes)
}

// turnRead is what finishing a chore's turn is decided from, read at once and
// before anyone has checked who may see it. Each part has its own error:
// what a missing one means depends on the others.
type turnRead struct {
	chore      *models.Chore
	choreErr   error
	now        time.Time // the household's
	nowErr     error
	pending    *models.ChoreAssignment
	pendingErr error
	state      *models.ChoreRotationState
	stateErr   error
}

func (s *ChoreService) readTurn(ctx context.Context, choreID uuid.UUID) (t turnRead) {
	zones, ok := s.choreRepo.(interface {
		TimeZoneOfChore(ctx context.Context, choreID uuid.UUID) (string, error)
	})
	broke := trip.Together(ctx,
		func(ctx context.Context) error {
			t.chore, t.choreErr = s.choreRepo.GetChoreByID(ctx, choreID)
			if t.choreErr == nil && !ok {
				t.now, t.nowErr = s.householdNow(ctx, t.chore.GroupID)
			}
			return nil
		},
		func(ctx context.Context) error {
			if ok {
				zone, err := zones.TimeZoneOfChore(ctx, choreID)
				if err != nil {
					t.nowErr = fmt.Errorf("household time zone: %w", err)
				}
				t.now = time.Now().In(householdtime.Location(zone))
			}
			return nil
		},
		func(ctx context.Context) error {
			t.pending, t.pendingErr = s.choreRepo.GetPendingAssignmentByChore(ctx, choreID)
			return nil
		},
		func(ctx context.Context) error {
			t.state, t.stateErr = s.choreRepo.GetRotationState(ctx, choreID)
			return nil
		})
	if broke != nil {
		t.choreErr = broke
	}
	return t
}

// CompleteChoreTurn completes the chore's pending turn. With [turn], only
// that turn: one already done (and the chore moved on to the next person)
// answers a conflict instead of completing the next person's turn.
//
// [doneAt] is when the turn was done, for a tap queued offline and sent
// later: the completion is dated then and the next turn counts from then.
// It is used only within the past week; a clock far off counts as now.
func (s *ChoreService) CompleteChoreTurn(ctx context.Context, user *models.User, choreID uuid.UUID, turn *uuid.UUID, doneAt *time.Time, notes *string) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	t := s.readTurn(ctx, choreID)
	chore, err := t.chore, t.choreErr
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}

	now, err := t.now, t.nowErr
	if err != nil {
		return err
	}
	done := finishedAt(now, doneAt)

	assignment, err := t.pending, t.pendingErr
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			if turn != nil {
				return &api.ConflictError{Message: "that turn of the chore is already done"}
			}
			if chore.AssignmentType == "no-assignment" {
				return s.recordUnassignedExecution(ctx, user.ID, chore, notes, false, done)
			}
			return &api.NotFoundError{Resource: "pending assignment", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get pending assignment: %w", err)
	}
	if turn != nil && *turn != assignment.ID {
		return &api.ConflictError{Message: "that turn of the chore is already done"}
	}

	state, err := t.state, t.stateErr
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "rotation state", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get rotation state: %w", err)
	}

	nextState, nextAssignment, err := s.planRotation(ctx, chore, state, done, nextTurnFrom(done, assignment, now.Location()), &user.ID)
	if err != nil {
		return err
	}

	completion := &models.ChoreCompletion{
		AssignmentID: assignment.ID,
		CompletedBy:  user.ID,
		CompletedAt:  done,
		Notes:        notes,
	}

	processed, err := s.choreRepo.CompleteAssignmentAndAdvance(ctx, assignment.ID, "completed", done, nil, completion, nextState, nextAssignment)
	if err != nil {
		return fmt.Errorf("failed to complete chore: %w", err)
	}
	if !processed {
		return &api.ConflictError{Message: "assignment already processed"}
	}

	s.publishChore("chore:completed", chore.GroupID, choreID)
	return nil
}

// SkipChore marks the current pending assignment as skipped and rotates.
func (s *ChoreService) SkipChore(ctx context.Context, user *models.User, choreID uuid.UUID, skipReason *string) error {
	return s.SkipChoreTurn(ctx, user, choreID, nil, nil, skipReason)
}

// SkipChoreTurn skips the chore's pending turn. With [turn], only that turn:
// one already done or skipped (the chore moved on to the next person)
// answers a conflict instead of skipping the next person's turn. [doneAt]
// is when it was skipped, as for CompleteChoreTurn; the skipped occasion is
// gone, so the next turn counts from the later of then and its own day.
func (s *ChoreService) SkipChoreTurn(ctx context.Context, user *models.User, choreID uuid.UUID, turn *uuid.UUID, doneAt *time.Time, skipReason *string) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	t := s.readTurn(ctx, choreID)
	chore, err := t.chore, t.choreErr
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}

	assignment, err := t.pending, t.pendingErr
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			if turn != nil {
				return &api.ConflictError{Message: "that turn of the chore is already done"}
			}
			if chore.AssignmentType == "no-assignment" {
				return &api.ValidationError{Field: "assignment_type", Message: "unassigned chores cannot be skipped"}
			}
			return &api.NotFoundError{Resource: "pending assignment", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get pending assignment: %w", err)
	}
	if turn != nil && *turn != assignment.ID {
		return &api.ConflictError{Message: "that turn of the chore is already done"}
	}

	now, err := t.now, t.nowErr
	if err != nil {
		return err
	}
	done := finishedAt(now, doneAt)

	state, err := t.state, t.stateErr
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "rotation state", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get rotation state: %w", err)
	}

	nextState, nextAssignment, err := s.planRotation(ctx, chore, state, done, nextTurnFrom(done, assignment, now.Location()), nil)
	if err != nil {
		return err
	}

	processed, err := s.choreRepo.CompleteAssignmentAndAdvance(ctx, assignment.ID, "skipped", done, skipReason, nil, nextState, nextAssignment)
	if err != nil {
		return fmt.Errorf("failed to skip chore: %w", err)
	}
	if !processed {
		return &api.ConflictError{Message: "assignment already processed"}
	}

	s.recordTurnChange(ctx, models.ChoreTurnChange{
		GroupID: chore.GroupID, ChoreID: choreID, Kind: models.ChoreTurnSkipped,
		ChangedBy: user.ID, AssigneeBefore: &assignment.UserID,
	})
	s.publishChore("chore:skipped", chore.GroupID, choreID)
	return nil
}

// RescheduleChore updates the current pending assignment's due date and assignee.
func (s *ChoreService) RescheduleChore(ctx context.Context, user *models.User, choreID uuid.UUID, dueDate *time.Time, assigneeID *uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	if dueDate != nil && dueDate.Before(time.Now().UTC().Add(-time.Minute)) {
		return &api.ValidationError{Field: "due_date", Message: "due date cannot be in the past"}
	}

	assignment, err := s.choreRepo.GetPendingAssignmentByChore(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "pending assignment", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get pending assignment: %w", err)
	}
	before := *assignment
	if dueDate != nil {
		normalized := dueDate.UTC()
		assignment.DueDate = &normalized
	}
	if assigneeID != nil {
		assignee, err := memberNamed(ctx, s.groupRepo, chore.GroupID, *assigneeID)
		if err != nil {
			return err
		}
		assignment.UserID = assignee
	}
	if err := s.choreRepo.UpdateAssignment(ctx, assignment); err != nil {
		return fmt.Errorf("failed to reschedule assignment: %w", err)
	}
	// Handed to someone else, or moved to another day: household news.
	change := models.ChoreTurnChange{
		GroupID: chore.GroupID, ChoreID: choreID, ChangedBy: user.ID,
		AssigneeBefore: &before.UserID, AssigneeAfter: &assignment.UserID, DueAfter: assignment.DueDate,
	}
	switch {
	case assignment.UserID != before.UserID:
		change.Kind = models.ChoreTurnHandedOn
	case assignment.DueDate != nil && (before.DueDate == nil || !assignment.DueDate.Equal(*before.DueDate)):
		change.Kind = models.ChoreTurnRescheduled
	}
	if change.Kind != "" {
		s.recordTurnChange(ctx, change)
	}
	s.publishChore("chore:rescheduled", chore.GroupID, choreID)
	return nil
}

// finishedTime is when a finished turn was done or skipped, else when it
// was handed out.
func finishedTime(a *models.ChoreAssignment) time.Time {
	if a.CompletedAt != nil {
		return *a.CompletedAt
	}
	return a.AssignedAt
}

// finishedAt is when a turn was done or skipped: [doneAt] (a tap queued and
// sent later) within the past week, else [now].
func finishedAt(now time.Time, doneAt *time.Time) time.Time {
	if doneAt != nil {
		if at := doneAt.In(now.Location()); at.Before(now) && at.After(now.AddDate(0, 0, -7)) {
			return at
		}
	}
	return now
}

// nextTurnFrom is what the next turn's due date counts from: when this one
// was finished, or its own day when finished early (bins put out the night
// before a Monday turn must not come back that Monday).
func nextTurnFrom(done time.Time, finished *models.ChoreAssignment, loc *time.Location) time.Time {
	if finished.DueDate != nil && finished.DueDate.After(done) {
		return finished.DueDate.In(loc)
	}
	return done
}

// UndoLastChoreExecution restores the latest completed/skipped assignment as pending.
func (s *ChoreService) UndoLastChoreExecution(ctx context.Context, user *models.User, choreID uuid.UUID) error {
	return s.UndoChoreTurn(ctx, user, choreID, nil)
}

// UndoChoreTurn restores the latest completed/skipped assignment as pending.
// With [turn], only when that is the latest: an undo sent after a housemate
// finished the next turn answers a conflict instead of taking theirs back.
func (s *ChoreService) UndoChoreTurn(ctx context.Context, user *models.User, choreID uuid.UUID, turn *uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}

	assignments, err := s.choreRepo.ListAssignments(ctx, choreID, 100, 0)
	if err != nil {
		return fmt.Errorf("failed to list assignments: %w", err)
	}

	// The latest by when it was finished: a Done sent late is dated when it
	// was done, so the turn it started can have been handed out earlier than
	// the one it finished.
	var latestFinished *models.ChoreAssignment
	for i := range assignments {
		a := &assignments[i]
		if a.Status != "completed" && a.Status != "skipped" {
			continue
		}
		if latestFinished == nil || finishedTime(a).After(finishedTime(latestFinished)) {
			latestFinished = a
		}
	}
	if latestFinished == nil {
		return &api.NotFoundError{Resource: "finished assignment", ID: choreID.String()}
	}
	if turn != nil && *turn != latestFinished.ID {
		return &api.ConflictError{Message: "that turn of the chore has moved on"}
	}
	// An unassigned chore's executions are records, not turns: undoing one
	// removes it, completion and all, rather than handing the chore to
	// whoever had done it.
	if chore.AssignmentType == "no-assignment" {
		if err := s.choreRepo.DeleteAssignment(ctx, latestFinished.ID); err != nil {
			return fmt.Errorf("failed to remove execution: %w", err)
		}
		s.publishChore("chore:rescheduled", chore.GroupID, choreID)
		return nil
	}

	var successorUserID *uuid.UUID
	if pending, err := s.choreRepo.GetPendingAssignmentByChore(ctx, choreID); err == nil && pending.ID != latestFinished.ID {
		successorUserID = &pending.UserID
		if err := s.choreRepo.DeleteAssignment(ctx, pending.ID); err != nil {
			return fmt.Errorf("failed to delete successor pending assignment: %w", err)
		}
	} else if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("failed to get pending assignment: %w", err)
	}

	latestFinished.Status = "pending"
	latestFinished.CompletedAt = nil
	if err := s.choreRepo.UpdateAssignment(ctx, latestFinished); err != nil {
		return fmt.Errorf("failed to restore assignment: %w", err)
	}
	if successorUserID != nil {
		state, err := s.choreRepo.GetRotationState(ctx, choreID)
		if err != nil {
			return fmt.Errorf("failed to get rotation state: %w", err)
		}
		state.CurrentIndex = indexOfUUID(state.MemberOrder, *successorUserID)
		if err := s.choreRepo.UpdateRotationState(ctx, state); err != nil {
			return fmt.Errorf("failed to restore rotation state: %w", err)
		}
	}
	// The chore is due again: the event the app refreshes current chores on
	// (and home screen widgets refresh on), as for a reschedule.
	s.publishChore("chore:rescheduled", chore.GroupID, choreID)
	return nil
}

// GetAssignments returns assignments for a chore.
func (s *ChoreService) GetAssignments(ctx context.Context, user *models.User, choreID uuid.UUID, limit, offset int) ([]models.ChoreAssignment, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return nil, fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return nil, err
	}
	return s.choreRepo.ListAssignments(ctx, choreID, limit, offset)
}

// recordUnassignedExecution records a turn of an unassigned chore done (or
// skipped) by [userID] at [now].
func (s *ChoreService) recordUnassignedExecution(ctx context.Context, userID uuid.UUID, chore *models.Chore, notes *string, skipped bool, now time.Time) error {
	status := "completed"
	if skipped {
		status = "skipped"
	}
	assignment := &models.ChoreAssignment{
		ChoreID:     chore.ID,
		UserID:      userID,
		Status:      status,
		DueDate:     nextDue(now, chore),
		AssignedAt:  now,
		CompletedAt: &now,
	}
	if err := s.choreRepo.CreateAssignment(ctx, assignment); err != nil {
		return fmt.Errorf("failed to create unassigned execution: %w", err)
	}
	if !skipped {
		completion := &models.ChoreCompletion{
			AssignmentID: assignment.ID,
			CompletedBy:  userID,
			CompletedAt:  now,
			Notes:        notes,
		}
		if err := s.choreRepo.CreateCompletion(ctx, completion); err != nil {
			return fmt.Errorf("failed to record completion: %w", err)
		}
	}
	return nil
}

// rotateAndAssign advances the rotation state and creates the next assignment.
func (s *ChoreService) rotateAndAssign(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState) error {
	now, err := s.householdNow(ctx, chore.GroupID)
	if err != nil {
		return err
	}
	assigneeID, nextIndex, err := s.pickAssignee(ctx, chore, state, nil, now, dueDay(now, chore))
	if err != nil {
		return err
	}
	if assigneeID == nil {
		return nil
	}

	state.CurrentIndex = nextIndex
	if err := s.choreRepo.UpdateRotationState(ctx, state); err != nil {
		return fmt.Errorf("failed to update rotation state: %w", err)
	}
	assignment := &models.ChoreAssignment{
		ChoreID:    chore.ID,
		UserID:     *assigneeID,
		Status:     "pending",
		DueDate:    nextDue(now, chore),
		AssignedAt: now,
	}
	if err := s.choreRepo.CreateAssignment(ctx, assignment); err != nil {
		return fmt.Errorf("failed to create assignment: %w", err)
	}
	return nil
}

// planRotation mirrors rotateAndAssign's decision but performs NO writes,
// returning the rotation state and next assignment objects to persist atomically
// (or nil, nil for chores that do not auto-assign a successor).
//
// completedUserID is the user whose completion (not skip) is being recorded in
// the same transaction; pass nil for skips. It exists only to preserve the
// "who-least-did-first" count (see pickAssignee).
// planRotation picks the next turn, assigned at [now] and due by the
// chore's rule counted from [dueFrom].
func (s *ChoreService) planRotation(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState, now, dueFrom time.Time, completedUserID *uuid.UUID) (*models.ChoreRotationState, *models.ChoreAssignment, error) {
	assigneeID, nextIndex, err := s.pickAssignee(ctx, chore, state, completedUserID, now, dueDay(dueFrom, chore))
	if err != nil {
		return nil, nil, err
	}
	if assigneeID == nil {
		return nil, nil, nil
	}
	state.CurrentIndex = nextIndex
	next := &models.ChoreAssignment{
		ChoreID:    chore.ID,
		UserID:     *assigneeID,
		Status:     "pending",
		DueDate:    nextDue(dueFrom, chore),
		AssignedAt: now,
	}
	return state, next, nil
}

// pickAssignee gives out a chore's turn due on [due] by its assignment type
// (choreschedule.PickAssignee): someone away that day is passed over, and
// "whoever has done least" weighs the effort each member did against their
// share of the work done while they were home. completedUserID is whoever is completing the pending turn
// right now, counted as done though its row is still pending.
func (s *ChoreService) pickAssignee(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState, completedUserID *uuid.UUID, now, due time.Time) (*uuid.UUID, int, error) {
	if chore.AssignmentType == choreschedule.AssignNone {
		return nil, state.CurrentIndex, nil
	}
	if len(state.MemberOrder) == 0 {
		return nil, state.CurrentIndex, &api.ValidationError{Field: "member_order", Message: "no members in rotation"}
	}
	ledger, err := s.choreRepo.RotationContext(ctx, chore.GroupID, now)
	if err != nil {
		return nil, state.CurrentIndex, fmt.Errorf("failed to read the household's turns: %w", err)
	}
	if completedUserID != nil {
		ledger.Add(*completedUserID, now, choreEffort(chore))
	}
	chosen, nextIndex := choreschedule.PickAssignee(chore.AssignmentType, state.MemberOrder, state.CurrentIndex, ledger.SharesFor(chore.ID), ledger.AwayOn(due))
	return &chosen, nextIndex, nil
}

// createAssignmentForCurrentIndex creates an assignment for the user at the current index without advancing.
func (s *ChoreService) createAssignmentForCurrentIndex(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState) error {
	if len(state.MemberOrder) == 0 {
		return nil
	}
	userID := state.MemberOrder[state.CurrentIndex]
	now, err := s.householdNow(ctx, chore.GroupID)
	if err != nil {
		return err
	}
	assignment := &models.ChoreAssignment{
		ChoreID:    chore.ID,
		UserID:     userID,
		Status:     "pending",
		AssignedAt: now,
	}
	assignment.DueDate = nextDue(now, chore)
	return s.choreRepo.CreateAssignment(ctx, assignment)
}

// rebuildChorePageSize is the repository's largest page, so even a household
// with hundreds of chores is rebuilt in a few reads.
const rebuildChorePageSize = 500

// RebuildMemberOrdersForGroup brings every chore rotation in a group in line
// with its current members. The group service calls it whenever someone joins
// or leaves, so a chore created before a member joined still reaches them.
// Members who stay keep their place, newcomers join the end of the order, and
// members who left drop out; the person due next stays due next (see
// reconcileMemberOrder). A chore limited to named members only ever admits
// those members, as at creation.
func (s *ChoreService) RebuildMemberOrdersForGroup(ctx context.Context, groupID uuid.UUID) error {
	members, err := s.groupRepo.ListMembershipsByGroup(ctx, groupID)
	if err != nil {
		return fmt.Errorf("failed to list group members: %w", err)
	}

	var chores []models.Chore
	for offset := 0; ; offset += rebuildChorePageSize {
		page, err := s.choreRepo.ListChoresByGroup(ctx, groupID, rebuildChorePageSize, offset)
		if err != nil {
			return fmt.Errorf("failed to list chores: %w", err)
		}
		chores = append(chores, page...)
		if len(page) < rebuildChorePageSize {
			break
		}
	}
	if len(chores) == 0 {
		return nil
	}

	choreIDs := make([]uuid.UUID, 0, len(chores))
	for _, chore := range chores {
		choreIDs = append(choreIDs, chore.ID)
	}
	states, err := s.choreRepo.GetRotationStatesByChoreIDs(ctx, choreIDs)
	if err != nil {
		return fmt.Errorf("failed to get rotation states: %w", err)
	}
	stateByChoreID := make(map[uuid.UUID]models.ChoreRotationState, len(states))
	for _, state := range states {
		stateByChoreID[state.ChoreID] = state
	}

	var updatedStates []models.ChoreRotationState
	for _, chore := range chores {
		state, ok := stateByChoreID[chore.ID]
		if !ok {
			continue
		}

		order, index := reconcileMemberOrder(state.MemberOrder, state.CurrentIndex, rotationMembers(members, chore.AssignmentConfig))
		if slices.Equal(order, state.MemberOrder) && index == state.CurrentIndex {
			continue
		}
		state.MemberOrder = order
		state.CurrentIndex = index
		updatedStates = append(updatedStates, state)
	}

	if len(updatedStates) > 0 {
		if err := s.choreRepo.BulkUpdateRotationStates(ctx, updatedStates); err != nil {
			return fmt.Errorf("batch update rotation states: %w", err)
		}
	}
	return nil
}

// SyncMemberOrderForGroup is an alias for RebuildMemberOrdersForGroup; it is
// the hook GroupService runs after a membership change (SetMemberOrderSyncer).
func (s *ChoreService) SyncMemberOrderForGroup(ctx context.Context, groupID uuid.UUID) error {
	return s.RebuildMemberOrdersForGroup(ctx, groupID)
}

// rotationMembers lists the active members a chore rotates through: everyone,
// or only the members named in its assignment config when it has one. Once
// everyone it names has moved out it is the household's, as leaving makes it
// (passOnFormerMembersChoreTurns), not a chore nobody can finish.
func rotationMembers(members []models.GroupMembership, allowed []uuid.UUID) []uuid.UUID {
	order := make([]uuid.UUID, 0, len(members))
	for _, m := range members {
		if len(allowed) == 0 || containsUUID(allowed, m.UserID) {
			order = append(order, m.UserID)
		}
	}
	if len(order) == 0 && len(allowed) > 0 {
		return rotationMembers(members, nil)
	}
	return order
}

// reconcileMemberOrder updates a rotation for a new set of eligible members
// without reshuffling it. Members who stay keep their relative order, eligible
// members not yet in it are appended, and members no longer eligible are
// dropped. currentIndex points at the person due next (one past the pending
// assignee); the returned index points at the same person, or, if they left,
// at the first remaining member after them. Pending assignments are never
// touched, so whoever holds this turn keeps it.
func reconcileMemberOrder(order []uuid.UUID, currentIndex int, eligible []uuid.UUID) ([]uuid.UUID, int) {
	isEligible := make(map[uuid.UUID]bool, len(eligible))
	for _, id := range eligible {
		isEligible[id] = true
	}
	next := make([]uuid.UUID, 0, len(eligible))
	placed := make(map[uuid.UUID]bool, len(eligible))
	for _, id := range order {
		if isEligible[id] && !placed[id] {
			next = append(next, id)
			placed[id] = true
		}
	}
	for _, id := range eligible {
		if !placed[id] {
			next = append(next, id)
			placed[id] = true
		}
	}

	if len(next) == 0 || len(order) == 0 {
		return next, 0
	}
	if currentIndex < 0 || currentIndex >= len(order) {
		currentIndex = 0
	}
	// A rotation of one hands every turn to the same person, so the turn just
	// given out was theirs and whoever joined goes next.
	if len(order) == 1 && isEligible[order[0]] {
		return next, (indexOfUUID(next, order[0]) + 1) % len(next)
	}
	for step := range order {
		candidate := order[(currentIndex+step)%len(order)]
		if isEligible[candidate] {
			return next, indexOfUUID(next, candidate)
		}
	}
	return next, 0
}

// householdNow is the current instant in the household's time zone, so due
// dates, weekdays and "today" follow the household's calendar, not UTC's.
// maxAwayDays bounds one holiday: a year away is moving out.
const maxAwayDays = 366

// awayEndedWindow is how far back the reader's own ended time away is sent
// (plans/072, thread 6): long enough to be told on the next visit.
const awayEndedWindow = 14

// ListAway returns the household's holidays that are not over yet, and with
// [ended] the reader's own time away that ended in the last two weeks and
// passed turns on (each with Handed), after them.
func (s *ChoreService) ListAway(ctx context.Context, user *models.User, groupID uuid.UUID, ended bool) ([]models.MemberAway, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	now, err := s.householdNow(ctx, groupID)
	if err != nil {
		return nil, err
	}
	today := choreschedule.Day(now)
	var away, over []models.MemberAway
	err = trip.Together(ctx,
		func(ctx context.Context) (err error) {
			away, err = s.choreRepo.ListMemberAway(ctx, groupID, today)
			return err
		},
		func(ctx context.Context) (err error) {
			if ended {
				over, err = s.choreRepo.ListEndedAwayOf(ctx, groupID, user.ID, today.AddDate(0, 0, -awayEndedWindow), today)
			}
			return err
		})
	if err != nil {
		return nil, err
	}
	if !ended {
		return away, nil
	}
	return append(away, over...), nil
}

// SetAway records that the member is away from startsOn to endsOn (the
// household's dates, both included) and passes their open turns due in that
// time to housemates. Only for themselves: it silences their reminders and
// moves their turns, which is theirs to say.
func (s *ChoreService) SetAway(ctx context.Context, user *models.User, groupID uuid.UUID, startsOn, endsOn string) (*models.MemberAway, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, err
	}
	start, err := time.Parse(time.DateOnly, startsOn)
	if err != nil {
		return nil, &api.ValidationError{Field: "starts_on", Message: "starts_on must be a date (YYYY-MM-DD)"}
	}
	end, err := time.Parse(time.DateOnly, endsOn)
	if err != nil {
		return nil, &api.ValidationError{Field: "ends_on", Message: "ends_on must be a date (YYYY-MM-DD)"}
	}
	now, err := s.householdNow(ctx, groupID)
	if err != nil {
		return nil, err
	}
	today := choreschedule.Day(now)
	switch {
	case end.Before(start):
		return nil, &api.ValidationError{Field: "ends_on", Message: "ends_on must not be before starts_on"}
	case end.Before(today):
		return nil, &api.ValidationError{Field: "ends_on", Message: "that time away is already over"}
	case start.Before(today.AddDate(0, 0, -choreschedule.FairnessWindowDays)):
		return nil, &api.ValidationError{Field: "starts_on", Message: "starts_on is too far back"}
	case end.Sub(start) > maxAwayDays*24*time.Hour:
		return nil, &api.ValidationError{Field: "ends_on", Message: fmt.Sprintf("time away is at most %d days", maxAwayDays)}
	}
	if err := s.choreRepo.SetMemberAway(ctx, groupID, user.ID, start, end); err != nil {
		return nil, err
	}
	if err := s.passOnTurns(ctx, groupID, user.ID, choreschedule.DateRange{Start: start, End: end}, models.HandedAway, now); err != nil {
		return nil, err
	}
	// Household news (plans/072 ripples): each housemate's app tells it once
	// in the features it changes. Best effort: the time away stands.
	if err := s.groupRepo.RecordHouseholdChange(ctx, models.HouseholdChange{
		GroupID: groupID, Kind: models.HouseholdChangeMemberAway, ActorID: user.ID,
		TargetUserID: &user.ID, Detail: start.Format(time.DateOnly), DueOn: &end,
	}); err != nil {
		log.Warn().Err(err).Str("group_id", groupID.String()).Msg("record time away")
	}
	s.publishStay(groupID, user.ID)
	return &models.MemberAway{UserID: user.ID, StartsOn: startsOn, EndsOn: endsOn}, nil
}

// ClearAway ends the member's time away: they are home from today.
func (s *ChoreService) ClearAway(ctx context.Context, user *models.User, groupID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return err
	}
	now, err := s.householdNow(ctx, groupID)
	if err != nil {
		return err
	}
	if err := s.choreRepo.ClearMemberAway(ctx, groupID, user.ID, choreschedule.Day(now)); err != nil {
		return err
	}
	s.publishStay(groupID, user.ID)
	return nil
}

// publishStay tells open apps that a member's time away changed, with the
// event for a last day (D-62): apps already read members and news again on it.
func (s *ChoreService) publishStay(groupID, userID uuid.UUID) {
	publishDomainEvent(s.hub, "member:stay_changed", groupID, map[string]string{"user_id": userID.String()})
}

// PassOnTurnsAfterStay gives a temporary member's open turns due after
// their last day to the housemates the chores would pick (GroupService
// calls it once the day is saved, which the rotation reads as away from the
// day after).
func (s *ChoreService) PassOnTurnsAfterStay(ctx context.Context, groupID, userID uuid.UUID, leavesOn time.Time) error {
	now, err := s.householdNow(ctx, groupID)
	if err != nil {
		return err
	}
	gone := leavesOn.AddDate(0, 0, 1)
	return s.passOnTurns(ctx, groupID, userID, choreschedule.DateRange{Start: gone, End: gone.AddDate(100, 0, 0)}, models.HandedLeaving, now)
}

// passOnTurns gives each open turn of [userID] due while they are away to
// the housemate the chore would pick for that day, keeping its due date, so
// nothing waits for them and goes overdue. Each turn keeps who it came from
// and [reason] (plans/072, thread 6).
func (s *ChoreService) passOnTurns(ctx context.Context, groupID, userID uuid.UUID, away choreschedule.DateRange, reason string, now time.Time) error {
	turns, err := s.choreRepo.ListPendingTurnsOf(ctx, groupID, userID)
	if err != nil {
		return err
	}
	for _, turn := range turns {
		if turn.DueDate == nil {
			continue
		}
		due := turn.DueDate.In(now.Location())
		if !away.Contains(due) {
			continue
		}
		chore, err := s.choreRepo.GetChoreByID(ctx, turn.ChoreID)
		if err != nil {
			return fmt.Errorf("failed to get chore: %w", err)
		}
		state, err := s.choreRepo.GetRotationState(ctx, turn.ChoreID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				continue
			}
			return fmt.Errorf("failed to get rotation state: %w", err)
		}
		to, next, err := s.pickAssignee(ctx, chore, state, nil, now, due)
		if err != nil {
			return err
		}
		if to == nil || *to == userID {
			continue
		}
		state.CurrentIndex = next
		passed, err := s.choreRepo.PassTurn(ctx, turn.ID, userID, *to, reason, state)
		if err != nil {
			return err
		}
		if passed {
			s.publishChore("chore:updated", groupID, chore.ID)
		}
	}
	return nil
}

func (s *ChoreService) householdNow(ctx context.Context, groupID uuid.UUID) (time.Time, error) {
	zone, err := s.groupRepo.HouseholdTimeZone(ctx, groupID)
	if err != nil {
		return time.Time{}, fmt.Errorf("household time zone: %w", err)
	}
	return time.Now().In(householdtime.Location(zone)), nil
}

// dueStatus places a pending turn against now, whose location is the
// household's time zone: "today" ends at the household's midnight. A
// day-only turn (track_date_only) is due at its day's midnight and is late
// only once that day has passed.
func dueStatus(assignment *models.ChoreAssignment, dayOnly bool, now time.Time, dueSoonDays int) string {
	if assignment == nil || assignment.DueDate == nil {
		return "unscheduled"
	}
	due := assignment.DueDate.UTC()
	todayStart := householdtime.Midnight(now, 0)
	todayEnd := time.Date(now.Year(), now.Month(), now.Day(), 23, 59, 59, int(time.Second-time.Nanosecond), now.Location())
	lateFrom := now
	if dayOnly {
		lateFrom = todayStart
	}
	if due.Before(lateFrom) {
		return "overdue"
	}
	if !due.After(todayEnd) {
		return "due_today"
	}
	if dueSoonDays > 0 && !due.After(now.AddDate(0, 0, dueSoonDays)) {
		return "due_soon"
	}
	return "later"
}

func normalizeChoreDefaults(chore *models.Chore) {
	if chore.PeriodInterval <= 0 {
		chore.PeriodInterval = 1
	}
	if chore.AssignmentType == "" {
		chore.AssignmentType = "round-robin"
	}
	if chore.AssignmentType == "none" {
		chore.AssignmentType = "no-assignment"
	}
	if chore.AssignmentType == "alphabetical" {
		chore.AssignmentType = "in-alphabetical-order"
	}
	if chore.StartDate == nil {
		now := time.Now().UTC()
		chore.StartDate = &now
	}
}

func nextDue(from time.Time, chore *models.Chore) *time.Time {
	return choreschedule.NextDueForRule(from, choreschedule.Rule{
		Frequency:     chore.Frequency,
		Interval:      chore.PeriodInterval,
		PeriodConfig:  chore.PeriodConfig,
		StartDate:     chore.StartDate,
		TrackDateOnly: chore.TrackDateOnly,
		Rollover:      chore.Rollover,
	})
}

func containsUUID(values []uuid.UUID, target uuid.UUID) bool {
	for _, value := range values {
		if value == target {
			return true
		}
	}
	return false
}

func indexOfUUID(values []uuid.UUID, target uuid.UUID) int {
	for i, value := range values {
		if value == target {
			return i
		}
	}
	return 0
}

// ListSubtasks returns subtasks for a chore.
func (s *ChoreService) ListSubtasks(ctx context.Context, user *models.User, choreID uuid.UUID) ([]models.ChoreSubtask, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	var subtasks []models.ChoreSubtask
	err := trip.Together(ctx, func(ctx context.Context) error {
		chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
			}
			return fmt.Errorf("failed to get chore: %w", err)
		}
		return s.requireMembership(ctx, user.ID, chore.GroupID)
	}, func(ctx context.Context) (err error) {
		subtasks, err = s.choreRepo.ListSubtasksByChore(ctx, choreID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return subtasks, nil
}

// CreateSubtask creates a subtask for a chore.
func (s *ChoreService) CreateSubtask(ctx context.Context, user *models.User, subtask *models.ChoreSubtask) (*models.ChoreSubtask, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, subtask.ChoreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "chore", ID: subtask.ChoreID.String()}
		}
		return nil, fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return nil, err
	}
	if subtask.Title == "" {
		return nil, &api.ValidationError{Field: "title", Message: "subtask title is required"}
	}
	subtasks, err := s.choreRepo.ListSubtasksByChore(ctx, subtask.ChoreID)
	if err != nil {
		return nil, fmt.Errorf("failed to list subtasks: %w", err)
	}
	subtask.Position = len(subtasks)
	if err := s.choreRepo.CreateSubtask(ctx, subtask); err != nil {
		return nil, fmt.Errorf("failed to create subtask: %w", err)
	}
	s.publishChore("chore:subtask_created", chore.GroupID, subtask.ChoreID)
	return subtask, nil
}

// SubtaskChanges are the fields a subtask edit sends; nil leaves a field as
// it is. Ticking sends only Completed, a rename only Title.
type SubtaskChanges struct {
	Title     *string
	Completed *bool
	Position  *int
}

// UpdateSubtask applies the fields set in changes to a subtask.
func (s *ChoreService) UpdateSubtask(ctx context.Context, user *models.User, subtaskID uuid.UUID, changes SubtaskChanges) (*models.ChoreSubtask, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	existing, err := s.choreRepo.GetSubtaskByID(ctx, subtaskID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, &api.NotFoundError{Resource: "subtask", ID: subtaskID.String()}
		}
		return nil, fmt.Errorf("failed to get subtask: %w", err)
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, existing.ChoreID)
	if err != nil {
		return nil, fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return nil, err
	}
	if changes.Title != nil {
		if *changes.Title == "" {
			return nil, &api.ValidationError{Field: "title", Message: "subtask title is required"}
		}
		existing.Title = *changes.Title
	}
	if changes.Completed != nil {
		existing.Completed = *changes.Completed
	}
	if p := changes.Position; p != nil {
		if *p < 0 || *p > math.MaxInt32 {
			return nil, &api.ValidationError{Field: "position", Message: "position is out of range"}
		}
		existing.Position = *p
	}
	if err := s.choreRepo.UpdateSubtask(ctx, existing); err != nil {
		return nil, fmt.Errorf("failed to update subtask: %w", err)
	}
	s.publishChore("chore:subtask_updated", chore.GroupID, existing.ChoreID)
	return existing, nil
}

// DeleteSubtask deletes a subtask.
func (s *ChoreService) DeleteSubtask(ctx context.Context, user *models.User, subtaskID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	existing, err := s.choreRepo.GetSubtaskByID(ctx, subtaskID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "subtask", ID: subtaskID.String()}
		}
		return fmt.Errorf("failed to get subtask: %w", err)
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, existing.ChoreID)
	if err != nil {
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	if err := s.choreRepo.DeleteSubtask(ctx, subtaskID); err != nil {
		return err
	}
	s.publishChore("chore:subtask_deleted", chore.GroupID, existing.ChoreID)
	return nil
}

// ReorderSubtasks updates positions for subtasks of a chore.
func (s *ChoreService) ReorderSubtasks(ctx context.Context, user *models.User, choreID uuid.UUID, subtaskIDs []uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	for i, id := range subtaskIDs {
		subtask, err := s.choreRepo.GetSubtaskByID(ctx, id)
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.ValidationError{Field: "subtask_ids", Message: "subtask does not belong to chore"}
		}
		if err != nil {
			return fmt.Errorf("failed to get subtask %s: %w", id, err)
		}
		if subtask.ChoreID != choreID {
			return &api.ValidationError{Field: "subtask_ids", Message: "subtask does not belong to chore"}
		}
		subtask.Position = i
		if err := s.choreRepo.UpdateSubtask(ctx, subtask); err != nil {
			return fmt.Errorf("failed to update subtask position: %w", err)
		}
	}
	s.publishChore("chore:subtasks_reordered", chore.GroupID, choreID)
	return nil
}

// AddSuppliesToList creates list items from a chore's supplies on a specified list.
func (s *ChoreService) AddSuppliesToList(ctx context.Context, user *models.User, choreID uuid.UUID, listID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	chore, err := s.choreRepo.GetChoreByID(ctx, choreID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get chore: %w", err)
	}
	if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
		return err
	}
	list, err := s.listRepo.GetListByID(ctx, listID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "list", ID: listID.String()}
		}
		return fmt.Errorf("failed to get list: %w", err)
	}
	if list.GroupID != chore.GroupID {
		return &api.ValidationError{Field: "list_id", Message: "list does not belong to same group"}
	}

	for _, supply := range chore.Supplies {
		if supply == "" {
			continue
		}
		// The line says which chore it is for (plans/072 threads).
		item := &models.ListItem{
			ListID:     listID,
			Name:       supply,
			Checked:    false,
			AddedBy:    &user.ID,
			ForChoreID: &choreID,
		}
		if s.resolveCanonical != nil {
			if canonicalID, resolveErr := s.resolveCanonical(ctx, chore.GroupID, supply); resolveErr == nil {
				item.CanonicalItemID = canonicalID
			}
		}
		if err := s.listRepo.CreateItem(ctx, item); err != nil {
			return fmt.Errorf("failed to create list item for supply %s: %w", supply, err)
		}
		publishListItemEvent(s.hub, "list:item_created", list.GroupID, listID, item.ID)
	}
	return nil
}
