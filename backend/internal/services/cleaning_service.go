package services

import (
	"context"
	"errors"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// cleaningStore keeps the cleaning plan (plans/076) beside the chores that are
// its areas (repositories.ChoreRepository).
type cleaningStore interface {
	CleaningOf(ctx context.Context, groupID uuid.UUID) (*repositories.Cleaning, error)
	WholeCleaning(ctx context.Context, groupID uuid.UUID) (*repositories.Cleaning, error)
	NeedsTurnOver(ctx context.Context, groupID uuid.UUID) (bool, error)
	TurnOver(ctx context.Context, groupID uuid.UUID) (bool, error)
	SaveCleaningPlan(ctx context.Context, by, groupID, id uuid.UUID, to models.CleaningPlanChanges) (bool, error)
	StopCleaningPlan(ctx context.Context, by, id uuid.UUID) (uuid.UUID, error)
	SwapWeek(ctx context.Context, by, planID, id uuid.UUID, weekOn time.Time, a, b uuid.UUID) (uuid.UUID, error)
	SwapArea(ctx context.Context, by, area, to uuid.UUID) (bool, error)
	UndoSwap(ctx context.Context, by, planID, id uuid.UUID) (uuid.UUID, error)
	AreaTurn(ctx context.Context, area uuid.UUID, turn *uuid.UUID, at time.Time) (*models.ChoreAssignment, error)
	TickLate(ctx context.Context, turn, part uuid.UUID, on bool) error
	CompleteLate(ctx context.Context, turn uuid.UUID, done *models.ChoreCompletion) error
	HouseholdsToTurn(ctx context.Context) ([]uuid.UUID, error)
	ListPassedTurns(ctx context.Context) ([]repositories.OpenTurnOf, error)
}

const (
	maxAreas      = 30
	maxAreaParts  = 40
	maxAreaName   = 200
	maxPlanWeekNo = 100_000
)

var errNoPlans = &api.NotFoundError{Resource: "cleaning plan"}

// ListCleaning is ListChorePlan with the household's cleaning plan, nil
// without one. The areas are chores of the list.
func (s *ChoreService) ListCleaning(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset, dueSoonDays int) ([]models.CurrentChore, *models.CleaningPlan, error) {
	return s.currentChores(ctx, user, groupID, limit, offset, dueSoonDays, true)
}

// SaveCleaningPlan makes the household's cleaning plan, changes it, or starts
// one that was stopped again. Any member may (D-82).
func (s *ChoreService) SaveCleaningPlan(ctx context.Context, user *models.User, groupID, id uuid.UUID, to models.CleaningPlanChanges) error {
	if s.cleaning == nil {
		return errNoPlans
	}
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	if err := checkCleaning(&to, time.Now()); err != nil {
		return err
	}
	if _, err := s.cleaning.SaveCleaningPlan(ctx, user.ID, groupID, id, to); err != nil {
		return cleaningRefusal(err)
	}
	s.publishChore("chore:updated", groupID, id)
	return nil
}

func checkCleaning(to *models.CleaningPlanChanges, now time.Time) error {
	if n := to.EveryWeeks; n != nil && *n != 1 && *n != 2 && *n != 4 {
		return &api.ValidationError{Field: "every_weeks", Message: "every_weeks is 1, 2 or 4"}
	}
	if n := to.NextNo; n != nil && (*n < 0 || *n > maxPlanWeekNo) {
		return &api.ValidationError{Field: "next_no", Message: "next_no is out of range"}
	}
	today := choreschedule.Day(now.UTC())
	if d := to.WeekOn; d != nil && (d.After(today.AddDate(0, 0, 1)) || d.Before(today.AddDate(0, 0, -40))) {
		return &api.ValidationError{Field: "week_on", Message: "week_on is not a day of the running week"}
	}
	if d := to.SwapsOn; d != nil && (d.After(today.AddDate(0, 0, 40)) || d.Before(today.AddDate(0, 0, -40)) || to.WeekOn != nil && !d.After(*to.WeekOn)) {
		return &api.ValidationError{Field: "swaps_on", Message: "swaps_on is not a day of the coming weeks"}
	}
	if len(to.Areas) > maxAreas || len(to.People) > 1000 || len(to.Takes) > 100 {
		return &api.ValidationError{Field: "areas", Message: "that is too much for one plan"}
	}
	for i := range to.Areas {
		a := &to.Areas[i]
		a.Name = strings.TrimSpace(a.Name)
		if a.ID == uuid.Nil || a.Name == "" || len(a.Name) > maxAreaName || len(a.Parts) > maxAreaParts || a.Position < 0 || a.Position > 1000 {
			return &api.ValidationError{Field: "areas", Message: "an area needs an id and a name"}
		}
		for j := range a.Parts {
			p := &a.Parts[j]
			p.Title = strings.TrimSpace(p.Title)
			if p.ID == uuid.Nil || p.Title == "" || len(p.Title) > maxAreaName || p.Position < 0 || p.Position > 1000 {
				return &api.ValidationError{Field: "areas", Message: "a part needs an id and a name"}
			}
		}
	}
	return nil
}

// cleaningRefusal words what the plan's household has to say.
func cleaningRefusal(err error) error {
	switch {
	case errors.Is(err, repositories.ErrNotLivingThere):
		return &api.PermissionDeniedError{}
	case errors.Is(err, repositories.ErrOtherPlan):
		return &api.ConflictError{Message: "the household has a cleaning plan already", Reason: "plan_exists"}
	case errors.Is(err, repositories.ErrNoPlan):
		return errNoPlans
	case errors.Is(err, repositories.ErrWeekOver):
		return &api.ConflictError{Message: "that week of the cleaning plan is over", Reason: "week_over"}
	case errors.Is(err, repositories.ErrNothingToSwap):
		return &api.ConflictError{Message: "there is nothing to swap that week", Reason: "nothing_to_swap"}
	}
	return err
}

// StopCleaningPlan ends a plan; the chores that went into it are back.
func (s *ChoreService) StopCleaningPlan(ctx context.Context, user *models.User, id uuid.UUID) error {
	return s.planChange(user, id, func() (uuid.UUID, error) { return s.cleaning.StopCleaningPlan(ctx, user.ID, id) })
}

// SwapCleaningWeek has two people change places in the week that starts on
// weekOn.
func (s *ChoreService) SwapCleaningWeek(ctx context.Context, user *models.User, planID, id uuid.UUID, weekOn time.Time, a, b uuid.UUID) error {
	return s.planChange(user, planID, func() (uuid.UUID, error) { return s.cleaning.SwapWeek(ctx, user.ID, planID, id, weekOn, a, b) })
}

// UndoCleaningSwap takes a swap back.
func (s *ChoreService) UndoCleaningSwap(ctx context.Context, user *models.User, planID, id uuid.UUID) error {
	return s.planChange(user, planID, func() (uuid.UUID, error) { return s.cleaning.UndoSwap(ctx, user.ID, planID, id) })
}

func (s *ChoreService) planChange(user *models.User, id uuid.UUID, change func() (uuid.UUID, error)) error {
	if s.cleaning == nil {
		return errNoPlans
	}
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	groupID, err := change()
	if err != nil {
		return cleaningRefusal(err)
	}
	// Nothing written, nothing told: these handlers may run before it is
	// known who is asking (middleware.Hasty).
	if groupID != uuid.Nil {
		s.publishChore("chore:updated", groupID, id)
	}
	return nil
}

// daysTurned brings a household's chores in line with today, which the job
// does every quarter of an hour (TurnDays) and a read that comes first does
// itself: the week of the cleaning plan that is over is closed and the next
// opened, areas of people who left are given on, and the bins that were
// collected make room for the next time. fetched are the chores of those.
func (s *ChoreService) daysTurned(ctx context.Context, groupID uuid.UUID, week bool, fetched []uuid.UUID) error {
	if week {
		turned, err := s.cleaning.TurnOver(ctx, groupID)
		if err != nil {
			return err
		}
		if turned {
			s.publishChore("chore:updated", groupID, uuid.Nil)
		}
	}
	for _, chore := range fetched {
		if err := s.passFetched(ctx, chore); err != nil {
			return err
		}
	}
	return nil
}

// passFetched ends the turn of a chore whose day is over and that was fetched
// all the same (choreschedule.Fetched), and gives the next one that is still
// to come to whoever is next.
func (s *ChoreService) passFetched(ctx context.Context, choreID uuid.UUID) error {
	t := s.readTurn(ctx, choreID)
	switch {
	case t.choreErr != nil:
		return t.choreErr
	case errors.Is(t.pendingErr, pgx.ErrNoRows) || errors.Is(t.stateErr, pgx.ErrNoRows):
		return nil
	case t.pendingErr != nil:
		return t.pendingErr
	case t.householdErr != nil:
		return t.householdErr
	}
	state, err := t.rotation(choreID)
	if err != nil {
		return err
	}
	if len(state.MemberOrder) == 0 || !fetched(t.chore, t.pending, t.now) {
		return nil
	}
	from := t.pending.DueDate.In(t.now.Location())
	over := householdtime.Midnight(from, 1)
	for {
		due := nextDue(from, t.chore)
		if due == nil || !due.After(from) {
			return nil
		}
		if !choreschedule.Day(due.In(t.now.Location())).Before(choreschedule.Day(t.now)) {
			break
		}
		from = due.In(t.now.Location())
	}
	nextState, next, err := planRotation(t.chore, state, t.household, t.now, from, nil)
	if err != nil {
		return err
	}
	reason := repositories.SkippedPassed
	processed, err := s.choreRepo.CompleteAssignmentAndAdvance(ctx, t.pending.ID, "skipped", over, &reason, nil, nextState, next, nil)
	if err != nil {
		return err
	}
	if processed {
		s.publishChore("chore:updated", t.chore.GroupID, choreID)
	}
	return nil
}

func fetched(chore *models.Chore, open *models.ChoreAssignment, now time.Time) bool {
	return chore.IsActive && chore.PlanID == nil && open != nil && open.DueDate != nil &&
		chore.AssignmentType != choreschedule.AssignNone &&
		choreschedule.Fetched(chore.Name, chore.Frequency, open.DueDate.In(now.Location()), now)
}

// TurnDays is daysTurned for every household whose day has come. It answers
// how many weeks were opened and turns passed.
func (s *ChoreService) TurnDays(ctx context.Context) (weeks, passed int, err error) {
	if s.cleaning == nil {
		return 0, 0, nil
	}
	var households []uuid.UUID
	var open []repositories.OpenTurnOf
	if err := trip.Together(ctx, func(ctx context.Context) (err error) {
		households, err = s.cleaning.HouseholdsToTurn(ctx)
		return err
	}, func(ctx context.Context) (err error) {
		open, err = s.cleaning.ListPassedTurns(ctx)
		return err
	}); err != nil {
		return 0, 0, err
	}
	var failed []error
	for _, id := range households {
		if err := s.daysTurned(ctx, id, true, nil); err != nil {
			failed = append(failed, err)
			continue
		}
		weeks++
	}
	for _, o := range open {
		if !choreschedule.Collected(o.Name) {
			continue
		}
		if err := s.passFetched(ctx, o.Chore); err != nil {
			failed = append(failed, err)
			continue
		}
		passed++
	}
	return weeks, passed, errors.Join(failed...)
}

// areaTurn is the open turn of an area that somebody means who says turn (nil:
// the one that is open) and did something about it at at: theirs, or that of
// a week that is over.
func (s *ChoreService) areaTurn(ctx context.Context, t turnRead, turn *uuid.UUID, at time.Time) (*models.ChoreAssignment, error) {
	if t.pendingErr == nil && turn != nil && *turn == t.pending.ID {
		return t.pending, nil
	}
	if s.cleaning == nil {
		return nil, errNoPlans
	}
	if err := s.daysTurned(ctx, t.chore.GroupID, true, nil); err != nil {
		return nil, err
	}
	a, err := s.cleaning.AreaTurn(ctx, t.chore.ID, turn, at)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, &api.NotFoundError{Resource: "pending assignment", ID: t.chore.ID.String()}
	}
	return a, err
}

// inWeek is when something was done to a turn at an area: at, within its week
// and not in the future.
func inWeek(a *models.ChoreAssignment, now time.Time, at *time.Time) time.Time {
	when := now
	if at != nil && at.Before(now) {
		when = at.In(now.Location())
	}
	if a.DueDate != nil {
		if end := householdtime.Midnight(a.DueDate.In(now.Location()), 1).Add(-time.Second); when.After(end) {
			when = end
		}
	}
	if a.WeekOn != nil {
		if on, err := time.ParseInLocation(time.DateOnly, *a.WeekOn, now.Location()); err == nil && when.Before(on) {
			when = on
		}
	}
	return when
}

// finishArea crosses an area off for the week, or skips it: there is no next
// turn before the week is over. One of a week that is over counts for that.
func (s *ChoreService) finishArea(ctx context.Context, user *models.User, t turnRead, turn *uuid.UUID, doneAt *time.Time, status string, completion *models.ChoreCompletion, skipReason *string) error {
	if t.householdErr != nil {
		return t.householdErr
	}
	at := t.now
	if doneAt != nil {
		at = *doneAt
	}
	a, err := s.areaTurn(ctx, t, turn, at)
	if err != nil {
		return err
	}
	over := &api.ConflictError{Message: "that turn of the chore is already done"}
	done := inWeek(a, t.now, doneAt)
	if completion != nil {
		completion.AssignmentID, completion.CompletedAt = a.ID, done
	}
	switch {
	case a.Status == "pending":
		var change *models.ChoreTurnChange
		if status == "skipped" {
			change = &models.ChoreTurnChange{
				GroupID: t.chore.GroupID, ChoreID: t.chore.ID, Kind: models.ChoreTurnSkipped,
				ChangedBy: user.ID, AssigneeBefore: &a.UserID,
			}
		}
		processed, err := s.choreRepo.CompleteAssignmentAndAdvance(ctx, a.ID, status, done, skipReason, completion, nil, nil, change)
		if err != nil {
			return err
		}
		if !processed {
			return over
		}
	case a.Status == "skipped" && completion != nil:
		if err := s.completeLate(ctx, a.ID, completion); err != nil {
			return err
		}
	default:
		return over
	}
	s.publishChore("chore:completed", t.chore.GroupID, t.chore.ID)
	return nil
}

func (s *ChoreService) completeLate(ctx context.Context, turn uuid.UUID, completion *models.ChoreCompletion) error {
	err := s.cleaning.CompleteLate(ctx, turn, completion)
	if errors.Is(err, repositories.ErrTurnMovedOn) {
		return &api.ConflictError{Message: "that turn of the chore is already done"}
	}
	return err
}

// tickInArea ticks a part of an area for a turn that is not the open one as
// the phone had it: the open one after all, or that of a week that is over.
func (s *ChoreService) tickInArea(ctx context.Context, chore *models.Chore, part uuid.UUID, changes models.SubtaskChanges, at time.Time) (*models.ChoreSubtask, error) {
	over := &api.ConflictError{Message: "that turn of the chore is already done"}
	a, err := s.areaTurn(ctx, turnRead{chore: chore, pendingErr: pgx.ErrNoRows}, changes.Turn, at)
	if err != nil {
		return nil, err
	}
	switch a.Status {
	case "pending":
		changes.Turn = &a.ID
		subtask, err := s.choreRepo.UpdateSubtask(ctx, part, changes)
		if errors.Is(err, repositories.ErrTurnMovedOn) {
			return nil, over
		}
		return subtask, err
	case "skipped":
		if err := s.cleaning.TickLate(ctx, a.ID, part, *changes.Completed); err != nil {
			if errors.Is(err, repositories.ErrTurnMovedOn) {
				return nil, over
			}
			return nil, err
		}
		return s.choreRepo.GetSubtaskByID(ctx, part)
	}
	return nil, over
}

// editArea is EditChore for an area: its name, note, room and supplies are its
// own, when and by whom it is done is the plan's. Put away it leaves the plan.
func (s *ChoreService) editArea(ctx context.Context, user *models.User, area, to *models.Chore) (*models.Chore, error) {
	if !to.IsActive {
		return area, s.removeArea(ctx, user, area)
	}
	edited := *area
	edited.Name, edited.Description, edited.Category, edited.Supplies = to.Name, to.Description, to.Category, to.Supplies
	if err := s.choreRepo.UpdateChore(ctx, &edited); err != nil {
		return nil, err
	}
	s.publishChore("chore:updated", area.GroupID, area.ID)
	return &edited, nil
}

func (s *ChoreService) removeArea(ctx context.Context, user *models.User, area *models.Chore) error {
	if !area.IsActive {
		return nil
	}
	return s.SaveCleaningPlan(ctx, user, area.GroupID, *area.PlanID, models.CleaningPlanChanges{RemovedAreas: []uuid.UUID{area.ID}})
}

// handArea is RescheduleChore for an area: whoever is given it changes places
// with whoever had it, for this week. An area has no day to move.
func (s *ChoreService) handArea(ctx context.Context, user *models.User, area *models.Chore, to *uuid.UUID) error {
	if to == nil || s.cleaning == nil {
		return nil
	}
	who, err := memberNamed(ctx, s.groupRepo, area.GroupID, *to)
	if err != nil {
		return err
	}
	changed, err := s.cleaning.SwapArea(ctx, user.ID, area.ID, who)
	if err != nil {
		return cleaningRefusal(err)
	}
	if !changed { // as in planChange
		return nil
	}
	s.publishChore("chore:rescheduled", area.GroupID, area.ID)
	return nil
}

// tellAreas says who has which area next.
func tellAreas(current []models.CurrentChore, c *repositories.Cleaning) {
	if c.Plan == nil {
		return
	}
	next := c.Schedule().Week(1, c.Household.Living(), c.Household.Aways())
	ids := c.AreaIDs()
	for i := range current {
		if at := slices.Index(ids, current[i].Chore.ID); at >= 0 && len(next.Holders[at]) > 0 {
			current[i].NextAssigneeUserID = &next.Holders[at][0]
		}
	}
}
