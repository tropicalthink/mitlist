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
	cleaning         cleaningStore         // nil: a store that knows no cleaning plans
}

// NewChoreService creates a new ChoreService.
func NewChoreService(choreRepo repositories.ChoreRepo, groupRepo repositories.GroupRepo, listRepo repositories.ListRepo) *ChoreService {
	cleaning, _ := choreRepo.(cleaningStore)
	return &ChoreService{
		choreRepo: choreRepo,
		groupRepo: groupRepo,
		listRepo:  listRepo,
		cleaning:  cleaning,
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
	var members []models.GroupMembership
	var household *choreschedule.Household
	err := trip.Together(ctx,
		func(ctx context.Context) error {
			if err := s.requireMembership(ctx, user.ID, chore.GroupID); err != nil {
				return err
			}
			if chore.Name == "" {
				return &api.ValidationError{Field: "name", Message: "chore name is required"}
			}
			chore.Frequency = choreschedule.NormalizeFrequency(chore.Frequency)
			chore.RotationType = choreschedule.NormalizeRotationType(chore.RotationType, chore.Frequency)
			normalizeChoreDefaults(chore)
			return s.checkChoreInput(ctx, chore, nil)
		},
		func(ctx context.Context) (err error) {
			if members, err = s.groupRepo.ListMembershipsByGroup(ctx, chore.GroupID); err != nil {
				return fmt.Errorf("failed to list group members: %w", err)
			}
			return nil
		},
		func(ctx context.Context) (err error) {
			household, err = s.choreRepo.RotationOf(ctx, chore.GroupID)
			return err
		})
	if err != nil {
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
	now := nowIn(household)
	order := rotationMembers(members, chore.AssignmentConfig)
	state := &models.ChoreRotationState{MemberOrder: order, CurrentIndex: lightestStart(chore, order, household, now)}
	var first *models.ChoreAssignment
	if len(order) > 0 && chore.AssignmentType != choreschedule.AssignNone {
		first = turnForCurrentIndex(chore, state, now)
	}
	if err := s.choreRepo.SaveNewChore(ctx, chore, state, first); err != nil {
		return fmt.Errorf("failed to create chore: %w", err)
	}
	s.publishChore("chore:created", chore.GroupID, chore.ID)

	return nil
}

// lightestStart is where a new chore's rotation starts: with whoever holds
// the least open work in the household (their open turns' effort), the
// earlier in [order] on a tie, so chores set up together are shared out
// rather than all starting with the first member. Someone away on the first
// turn's day is passed over.
func lightestStart(chore *models.Chore, order []uuid.UUID, household *choreschedule.Household, now time.Time) int {
	away := household.Ledger(now).AwayOn(dueDay(now, chore))
	open := map[uuid.UUID]int{}
	for _, turn := range household.Open {
		open[turn.By] += turn.Points
	}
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
	var (
		chore       *models.Chore
		pending     *models.ChoreAssignment
		assignments []models.ChoreAssignment
		stats       *models.ChoreStats
		now         time.Time
		state       *models.ChoreRotationState
		absences    map[uuid.UUID][]choreschedule.DateRange
	)
	err := trip.Together(ctx,
		func(ctx context.Context) (err error) {
			chore, err = s.GetChore(ctx, user, choreID)
			return err
		},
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
			var zone string
			zone, absences, err = s.choreRepo.WhereaboutsOfChore(ctx, choreID, anyToday())
			now = time.Now().In(householdtime.Location(zone))
			return err
		},
		// Best-effort, like the dashboard listing: a failed read leaves the
		// "next up" affordance empty rather than failing the details.
		func(ctx context.Context) error {
			var err error
			if state, err = s.choreRepo.GetRotationState(ctx, choreID); err != nil {
				state = nil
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
	if pending != nil && state != nil && isSequentialAssignment(chore.AssignmentType) {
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
	current, _, err := s.currentChores(ctx, user, groupID, limit, offset, dueSoonDays, false)
	return current, err
}

// ListChorePlan is ListCurrentChores for an app that shows the household's
// whole plan: with who did what in the last weeks, the one change worth
// offering the reader (choreschedule.Learn), the chores that were put away and
// the one-offs done this week.
func (s *ChoreService) ListChorePlan(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset, dueSoonDays int) ([]models.CurrentChore, error) {
	current, _, err := s.currentChores(ctx, user, groupID, limit, offset, dueSoonDays, true)
	return current, err
}

func (s *ChoreService) currentChores(ctx context.Context, user *models.User, groupID uuid.UUID, limit, offset, dueSoonDays int, plan bool) ([]models.CurrentChore, *models.CleaningPlan, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, nil, err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return nil, nil, err
	}
	var (
		current   []models.CurrentChore
		zone      string
		order     rotations
		past      map[uuid.UUID]models.ChorePast
		subtasks  []models.ChoreSubtask
		thanks    map[uuid.UUID][]uuid.UUID
		household *choreschedule.Household
		cleaning  *repositories.Cleaning
		weekOver  bool
	)
	reads := []func(context.Context) error{}
	if history, ok := s.choreRepo.(choreHistoryReader); ok && plan {
		reads = append(reads, func(ctx context.Context) (err error) {
			past, err = history.ChorePasts(ctx, groupID, time.Now().AddDate(0, 0, -choreschedule.LearnDays))
			return err
		}, func(ctx context.Context) (err error) {
			household, err = s.choreRepo.RotationOf(ctx, groupID)
			return err
		}, func(ctx context.Context) (err error) {
			subtasks, err = history.ListSubtasksByGroup(ctx, groupID)
			return err
		}, func(ctx context.Context) (err error) {
			thanks, err = history.ListThanks(ctx, groupID, time.Now().AddDate(0, 0, -marksDays))
			return err
		})
	}
	if s.cleaning != nil {
		reads = append(reads, func(ctx context.Context) (err error) {
			if plan {
				cleaning, err = s.cleaning.CleaningOf(ctx, groupID)
			} else {
				weekOver, err = s.cleaning.NeedsTurnOver(ctx, groupID)
			}
			return err
		})
	}
	reads = append(reads,
		func(ctx context.Context) (err error) {
			current, zone, err = s.choreRepo.ListCurrentChoresByGroup(ctx, groupID, limit, offset)
			return err
		},
		func(ctx context.Context) error {
			order = s.rotationsOf(ctx, groupID)
			return nil
		})
	if err := trip.Together(ctx, reads...); err != nil {
		return nil, nil, err
	}
	now := time.Now().In(householdtime.Location(zone))
	if s.cleaning != nil {
		// Before the job came round: nobody is shown last week as this week.
		if cleaning != nil {
			cleaning.Household = household
			weekOver = cleaning.Due()
		}
		var gone []uuid.UUID
		for i := range current {
			if fetched(&current[i].Chore, current[i].PendingAssignment, now) {
				gone = append(gone, current[i].Chore.ID)
			}
		}
		if weekOver || len(gone) > 0 {
			if err := s.daysTurned(ctx, groupID, weekOver, gone); err != nil {
				return nil, nil, err
			}
			if err := trip.Together(ctx, reads...); err != nil {
				return nil, nil, err
			}
			if cleaning != nil {
				cleaning.Household = household
			}
		}
	}
	current = slices.DeleteFunc(current, func(c models.CurrentChore) bool {
		done := oneOffDone(&c)
		return !plan && (!c.Chore.IsActive || done != nil) || done != nil && now.Sub(*done) > 7*24*time.Hour
	})
	for i := range current {
		current[i].DueStatus = dueStatus(current[i].PendingAssignment, current[i].Chore.TrackDateOnly, now, dueSoonDays)
		current[i].AssignedToMe = current[i].PendingAssignment != nil && current[i].PendingAssignment.Holds(user.ID)
	}
	s.fillNextAssignees(ctx, groupID, current, order, now)
	if plan {
		tellPlan(current, user.ID, past, order, household, now)
		parts, news := map[uuid.UUID][]models.ChorePart{}, now.AddDate(0, 0, -thanksDays).Format(time.DateOnly)
		for _, part := range subtasks {
			parts[part.ChoreID] = append(parts[part.ChoreID], models.ChorePart{
				ID: part.ID, Title: part.Title, Completed: part.Completed, TickedBy: part.TickedBy, TickedAt: part.TickedAt,
			})
		}
		for i := range current {
			// None is said too: an app tells it from a server without them.
			current[i].Subtasks = append([]models.ChorePart{}, parts[current[i].Chore.ID]...)
			for j := range current[i].Marks {
				mark := &current[i].Marks[j]
				mark.Thanks = thanks[mark.ID]
				if mark.On < news {
					mark.ID = uuid.Nil
				}
			}
		}
	}
	if cleaning == nil {
		return current, nil, nil
	}
	tellAreas(current, cleaning)
	return current, cleaning.Tell(subtasks), nil
}

type choreHistoryReader interface {
	ChorePasts(ctx context.Context, groupID uuid.UUID, since time.Time) (map[uuid.UUID]models.ChorePast, error)
	ListSubtasksByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ChoreSubtask, error)
	ListThanks(ctx context.Context, groupID uuid.UUID, since time.Time) (map[uuid.UUID][]uuid.UUID, error)
}

// oneOffDone is when a chore that does not come back was done, else nil.
func oneOffDone(c *models.CurrentChore) *time.Time {
	if choreschedule.IsScheduled(c.Chore.Frequency) || c.PendingAssignment != nil ||
		c.LastAssignment == nil || c.LastAssignment.Status != "completed" {
		return nil
	}
	return c.LastAssignment.CompletedAt
}

// thanksDays is how long a done turn is news one says thanks for. The ids of
// older ones would make up most of a big household's answer.
const thanksDays = 14

// marksDays is how far back the app is told who did what: four weeks and the
// days of the week begun.
const marksDays = 35

// tellPlan adds to current what ListChorePlan promises.
func tellPlan(current []models.CurrentChore, reader uuid.UUID, past map[uuid.UUID]models.ChorePast, order rotations, household *choreschedule.Household, now time.Time) {
	people := map[uuid.UUID][]uuid.UUID{}
	for _, state := range order.states {
		people[state.ChoreID] = state.MemberOrder
	}
	plans := make([]choreschedule.Plan, 0, len(current))
	for i := range current {
		c := &current[i]
		if !c.Chore.IsActive {
			c.PendingAssignment, c.NextAssigneeUserID, c.AssignedToMe = nil, nil, false
		}
		history := past[c.Chore.ID]
		c.Marks = []models.ChoreMark{}
		for _, m := range history.Marks {
			if at := m.At.In(now.Location()); now.Sub(at) < marksDays*24*time.Hour {
				mark := models.ChoreMark{By: m.By, On: at.Format(time.DateOnly), ID: m.Turn}
				if m.Holder != m.By && m.Holder != uuid.Nil {
					mark.For = &m.Holder
				}
				c.Marks = append(c.Marks, mark)
			}
		}
		if c.Chore.PlanID != nil || c.Chore.RestsIn != nil {
			continue // the cleaning plan says when and who
		}
		plans = append(plans, choreschedule.Plan{
			ID: c.Chore.ID, Name: c.Chore.Name, Rule: ruleOf(&c.Chore), Assignment: c.Chore.AssignmentType,
			People: people[c.Chore.ID], Active: c.Chore.IsActive, Since: c.Chore.UpdatedAt,
			Marks: history.Marks, Declined: history.Declined, AnsweredAt: history.AnsweredAt,
		})
	}
	if household == nil {
		return
	}
	chore, offer, ok := choreschedule.Learn(plans, reader, household.Ledger(now).Shares(), now)
	for i := range current {
		if ok && current[i].Chore.ID == chore {
			current[i].Offer = &offer
		}
	}
}

// AnswerOffer takes a member's answer to an offer of choreschedule.Learn. A
// yes changes the plan as offered; a no is kept, and it is never offered
// again. Either way the household is left in peace for a while.
func (s *ChoreService) AnswerOffer(ctx context.Context, user *models.User, choreID uuid.UUID, offer choreschedule.Offer, yes bool) error {
	if _, err := s.GetChore(ctx, user, choreID); err != nil {
		return err
	}
	switch offer.Kind {
	case choreschedule.OfferPutAway, choreschedule.OfferMine:
	case choreschedule.OfferRhythm:
		if yes && (offer.EveryDays < 1 || offer.EveryDays > maxPeriodInterval) {
			return &api.ValidationError{Field: "every_days", Message: "every_days must be a number of days"}
		}
	case choreschedule.OfferWeekday:
		if yes && !choreschedule.IsWeekday(offer.Weekday) {
			return &api.ValidationError{Field: "weekday", Message: "weekday must be a day of the week"}
		}
	default:
		return &api.ValidationError{Field: "kind", Message: "unknown offer"}
	}
	history, ok := s.choreRepo.(interface {
		AnswerChoreOffer(ctx context.Context, choreID uuid.UUID, declined string) error
	})
	if !ok {
		return errors.New("offers cannot be answered here")
	}
	declined := ""
	if yes {
		_, err := s.EditChore(ctx, user, choreID, func(existing *models.Chore) *models.Chore {
			chore := *existing
			switch offer.Kind {
			case choreschedule.OfferPutAway:
				chore.IsActive = false
			case choreschedule.OfferMine:
				chore.AssignmentType, chore.AssignmentConfig = choreschedule.AssignRoundRobin, []uuid.UUID{user.ID}
			default:
				rule := choreschedule.AnsweredRule(ruleOf(existing), offer)
				chore.Frequency, chore.PeriodInterval, chore.PeriodConfig = rule.Frequency, rule.Interval, rule.PeriodConfig
			}
			return &chore
		})
		if err != nil {
			return err
		}
	} else {
		declined = choreschedule.DeclinedAs(offer.Kind, user.ID)
	}
	if err := history.AnswerChoreOffer(ctx, choreID, declined); err != nil {
		return fmt.Errorf("failed to keep the answer: %w", err)
	}
	return nil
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
	return s.EditChore(ctx, user, chore.ID, func(*models.Chore) *models.Chore { return chore })
}

// EditChore is UpdateChore to what edit makes of the chore as it is.
func (s *ChoreService) EditChore(ctx context.Context, user *models.User, choreID uuid.UUID, edit func(existing *models.Chore) *models.Chore) (*models.Chore, error) {
	// Any member can reshape a chore, as any member can file one: the chore
	// belongs to the household, and the app offers edit to everyone.
	existing, err := s.GetChore(ctx, user, choreID)
	if err != nil {
		return nil, err
	}
	chore := edit(existing)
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
	if existing.PlanID != nil {
		return s.editArea(ctx, user, existing, chore)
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
	if err := s.matchTurnToPlan(ctx, existing, chore); err != nil {
		return nil, err
	}
	s.publishChore("chore:updated", chore.GroupID, chore.ID)
	return chore, nil
}

// matchTurnToPlan moves a chore's open turn to the day its new plan says,
// counted from when the turn was handed out: a chore moved to Fridays is due
// on Friday, not once more on the old day. A chore taken up again after it was
// put away is due today at the earliest, not on the day it was left.
func (s *ChoreService) matchTurnToPlan(ctx context.Context, before, after *models.Chore) error {
	replanned := before.Frequency != after.Frequency || before.PeriodInterval != after.PeriodInterval ||
		!slices.Equal(before.PeriodConfig, after.PeriodConfig)
	back := !before.IsActive && after.IsActive
	if (!replanned && !back) || !after.IsActive || after.AssignmentType == choreschedule.AssignNone {
		return nil
	}
	t := s.readTurn(ctx, after.ID)
	if errors.Is(t.pendingErr, pgx.ErrNoRows) {
		return nil
	}
	if t.pendingErr != nil {
		return fmt.Errorf("failed to get pending assignment: %w", t.pendingErr)
	}
	if t.householdErr != nil {
		return t.householdErr
	}
	due := t.pending.DueDate
	if replanned {
		due = nextDue(t.pending.AssignedAt.In(t.now.Location()), after)
	}
	if due != nil && due.Before(t.now) {
		due = &t.now
	}
	if due == t.pending.DueDate || due != nil && t.pending.DueDate != nil && due.Equal(*t.pending.DueDate) {
		return nil
	}
	turn := *t.pending
	turn.DueDate = due
	if err := s.choreRepo.UpdateAssignment(ctx, &turn, nil); err != nil {
		return fmt.Errorf("failed to move open turn: %w", err)
	}
	return nil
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
	t := s.readTurn(ctx, after.ID)
	pending := t.pending
	if t.pendingErr != nil && !errors.Is(t.pendingErr, pgx.ErrNoRows) {
		return fmt.Errorf("failed to get pending assignment: %w", t.pendingErr)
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
	state := t.state
	if t.stateErr != nil {
		return fmt.Errorf("failed to get rotation state: %w", t.stateErr)
	}
	if t.householdErr != nil {
		return t.householdErr
	}
	if len(state.MemberOrder) == 0 {
		return nil
	}
	if state.CurrentIndex >= len(state.MemberOrder) {
		state.CurrentIndex = 0
	}
	if err := s.choreRepo.GiveTurn(ctx, state, turnForCurrentIndex(after, state, t.now)); err != nil {
		return fmt.Errorf("failed to start turns: %w", err)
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
	if chore.PlanID != nil {
		return s.removeArea(ctx, user, chore)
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
	t, err := s.turnFor(ctx, user, choreID)
	if err != nil {
		return err
	}
	if t.chore.PlanID != nil {
		return &api.ValidationError{Field: "chore", Message: "the cleaning plan hands this one out"}
	}
	if t.pendingErr == nil {
		return &api.ValidationError{Field: "pending_assignment", Message: "chore already has a pending assignment"}
	} else if !errors.Is(t.pendingErr, pgx.ErrNoRows) {
		return fmt.Errorf("failed to check pending assignment: %w", t.pendingErr)
	}
	state, err := t.rotation(choreID)
	if err != nil {
		return err
	}
	state, next, err := planRotation(t.chore, state, t.household, t.now, t.now, nil)
	if err != nil {
		return err
	}
	if next != nil {
		if err := s.choreRepo.GiveTurn(ctx, state, next); err != nil {
			return fmt.Errorf("failed to give the next turn: %w", err)
		}
	}
	s.publishChore("chore:rotated", t.chore.GroupID, choreID)
	return nil
}

// CompleteChore marks the current pending assignment as completed, records completion, and rotates.
func (s *ChoreService) CompleteChore(ctx context.Context, user *models.User, choreID uuid.UUID, notes *string) error {
	return s.CompleteChoreTurn(ctx, user, choreID, nil, nil, notes)
}

// turnRead is what a change to a chore's turns is decided from, read at once
// and before anyone has checked who may see it. Each part has its own error:
// what a missing one means depends on the others.
type turnRead struct {
	chore        *models.Chore
	choreErr     error
	pending      *models.ChoreAssignment
	pendingErr   error
	state        *models.ChoreRotationState
	stateErr     error
	household    *choreschedule.Household
	now          time.Time // the household's
	householdErr error
}

// rotation is the chore's, which every chore handed out in turns has.
func (t turnRead) rotation(choreID uuid.UUID) (*models.ChoreRotationState, error) {
	if errors.Is(t.stateErr, pgx.ErrNoRows) {
		return nil, &api.NotFoundError{Resource: "rotation state", ID: choreID.String()}
	}
	if t.stateErr != nil {
		return nil, fmt.Errorf("failed to get rotation state: %w", t.stateErr)
	}
	return t.state, t.householdErr
}

// readTurn reads a chore's turn, and what beside reads.
func (s *ChoreService) readTurn(ctx context.Context, choreID uuid.UUID, beside ...func(context.Context) error) (t turnRead) {
	broke := trip.Together(ctx, append([]func(context.Context) error{
		func(ctx context.Context) error {
			t.chore, t.choreErr = s.choreRepo.GetChoreByID(ctx, choreID)
			return nil
		},
		func(ctx context.Context) error {
			t.pending, t.pendingErr = s.choreRepo.GetPendingAssignmentByChore(ctx, choreID)
			return nil
		},
		func(ctx context.Context) error {
			t.state, t.stateErr = s.choreRepo.GetRotationState(ctx, choreID)
			return nil
		},
		func(ctx context.Context) error {
			if t.household, t.householdErr = s.choreRepo.RotationOfChore(ctx, choreID); t.householdErr == nil {
				t.now = nowIn(t.household)
			}
			return nil
		},
	}, beside...)...)
	if broke != nil {
		t.choreErr = broke
	}
	return t
}

// turnFor is readTurn for user, who has to live in the chore's household.
func (s *ChoreService) turnFor(ctx context.Context, user *models.User, choreID uuid.UUID, beside ...func(context.Context) error) (turnRead, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return turnRead{}, err
	}
	t := s.readTurn(ctx, choreID, beside...)
	if t.choreErr != nil {
		if errors.Is(t.choreErr, pgx.ErrNoRows) {
			return turnRead{}, &api.NotFoundError{Resource: "chore", ID: choreID.String()}
		}
		return turnRead{}, fmt.Errorf("failed to get chore: %w", t.choreErr)
	}
	if err := s.requireMembership(ctx, user.ID, t.chore.GroupID); err != nil {
		return turnRead{}, err
	}
	return t, nil
}

// CompleteChoreTurn completes the chore's pending turn. With [turn], only
// that turn: one already done (and the chore moved on to the next person)
// answers a conflict instead of completing the next person's turn.
//
// [doneAt] is when the turn was done, for a tap queued offline and sent
// later: the completion is dated then and the next turn counts from then.
// It is used only within the past week; a clock far off counts as now.
func (s *ChoreService) CompleteChoreTurn(ctx context.Context, user *models.User, choreID uuid.UUID, turn *uuid.UUID, doneAt *time.Time, notes *string) error {
	return s.CompleteChoreTurnBy(ctx, user, choreID, turn, doneAt, nil, notes)
}

// CompleteChoreTurnBy is CompleteChoreTurn, saying who did it: [doneBy] is a
// member who did it without telling the app, nil the caller. Whoever did
// somebody else's turn has done their own next one: they change places, so
// that covering for someone is never answered with a turn on top.
func (s *ChoreService) CompleteChoreTurnBy(ctx context.Context, user *models.User, choreID uuid.UUID, turn *uuid.UUID, doneAt *time.Time, doneBy *uuid.UUID, notes *string) error {
	t, err := s.turnFor(ctx, user, choreID)
	if err != nil {
		return err
	}
	chore := t.chore
	doer := user.ID
	if chore.PlanID != nil {
		if doneBy != nil && *doneBy != user.ID {
			if doer, err = memberNamed(ctx, s.groupRepo, chore.GroupID, *doneBy); err != nil {
				return err
			}
		}
		return s.finishArea(ctx, user, t, turn, doneAt, "completed", &models.ChoreCompletion{CompletedBy: doer, Notes: notes}, nil)
	}

	if t.householdErr != nil {
		return t.householdErr
	}
	done := finishedAt(t.now, doneAt)

	assignment, err := t.pending, t.pendingErr
	if turn != nil && s.cleaning != nil && (err == nil && *turn != assignment.ID || errors.Is(err, pgx.ErrNoRows)) {
		// Bins put out on their day by somebody without a connection, whose
		// turn was over when this arrived: they did it all the same.
		if late, lateErr := s.choreRepo.GetTurnOf(ctx, choreID, *turn); lateErr == nil && late.Status == "skipped" {
			if doneBy != nil && *doneBy != user.ID {
				if doer, err = memberNamed(ctx, s.groupRepo, chore.GroupID, *doneBy); err != nil {
					return err
				}
			}
			if err := s.completeLate(ctx, late.ID, &models.ChoreCompletion{AssignmentID: late.ID, CompletedBy: doer, CompletedAt: done, Notes: notes}); err != nil {
				return err
			}
			s.publishChore("chore:completed", chore.GroupID, choreID)
			return nil
		}
	}
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			if turn != nil {
				return &api.ConflictError{Message: "that turn of the chore is already done"}
			}
			if chore.AssignmentType == "no-assignment" {
				if doneBy != nil && *doneBy != user.ID {
					if doer, err = memberNamed(ctx, s.groupRepo, chore.GroupID, *doneBy); err != nil {
						return err
					}
				}
				if err := s.recordUnassignedExecution(ctx, doer, chore, notes, false, done); err != nil {
					return err
				}
				s.publishChore("chore:completed", chore.GroupID, choreID)
				return nil
			}
			return &api.NotFoundError{Resource: "pending assignment", ID: choreID.String()}
		}
		return fmt.Errorf("failed to get pending assignment: %w", err)
	}
	if turn != nil && *turn != assignment.ID {
		return &api.ConflictError{Message: "that turn of the chore is already done"}
	}

	state, err := t.rotation(choreID)
	if err != nil {
		return err
	}

	if doneBy != nil && *doneBy != user.ID {
		if doer, err = memberNamed(ctx, s.groupRepo, chore.GroupID, *doneBy); err != nil {
			return err
		}
	}
	if doer != assignment.UserID && takesTurns(chore) {
		choreschedule.SwapTurns(state.MemberOrder, assignment.UserID, doer)
	}
	var nextState *models.ChoreRotationState
	var nextAssignment *models.ChoreAssignment
	// A one-off is over once it is done: nobody has a next turn at it.
	if choreschedule.IsScheduled(chore.Frequency) {
		if nextState, nextAssignment, err = planRotation(chore, state, t.household, done, nextTurnFrom(done, assignment, t.now.Location()), &doer); err != nil {
			return err
		}
	}

	completion := &models.ChoreCompletion{
		AssignmentID: assignment.ID,
		CompletedBy:  doer,
		CompletedAt:  done,
		Notes:        notes,
	}

	processed, err := s.choreRepo.CompleteAssignmentAndAdvance(ctx, assignment.ID, "completed", done, nil, completion, nextState, nextAssignment, nil)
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
	t, err := s.turnFor(ctx, user, choreID)
	if err != nil {
		return err
	}
	chore := t.chore
	if chore.PlanID != nil {
		return s.finishArea(ctx, user, t, turn, doneAt, "skipped", nil, skipReason)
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

	if t.householdErr != nil {
		return t.householdErr
	}
	done := finishedAt(t.now, doneAt)

	state, err := t.rotation(choreID)
	if err != nil {
		return err
	}

	nextState, nextAssignment, err := planRotation(chore, state, t.household, done, nextTurnFrom(done, assignment, t.now.Location()), nil)
	if err != nil {
		return err
	}

	processed, err := s.choreRepo.CompleteAssignmentAndAdvance(ctx, assignment.ID, "skipped", done, skipReason, nil, nextState, nextAssignment, &models.ChoreTurnChange{
		GroupID: chore.GroupID, ChoreID: choreID, Kind: models.ChoreTurnSkipped,
		ChangedBy: user.ID, AssigneeBefore: &assignment.UserID,
	})
	if err != nil {
		return fmt.Errorf("failed to skip chore: %w", err)
	}
	if !processed {
		return &api.ConflictError{Message: "assignment already processed"}
	}

	s.publishChore("chore:skipped", chore.GroupID, choreID)
	return nil
}

// RescheduleChore updates the current pending assignment's due date and assignee.
func (s *ChoreService) RescheduleChore(ctx context.Context, user *models.User, choreID uuid.UUID, dueDate *time.Time, assigneeID *uuid.UUID) error {
	t, err := s.turnFor(ctx, user, choreID)
	if err != nil {
		return err
	}
	chore := t.chore
	// A move that waited on a phone without a connection may name a day gone
	// by, and an undone one the day it was due before: the turn is due since.
	if dueDate != nil && dueDate.Before(time.Now().AddDate(-1, 0, 0)) {
		return &api.ValidationError{Field: "due_date", Message: "due date cannot be more than a year ago"}
	}
	if chore.PlanID != nil {
		return s.handArea(ctx, user, chore, assigneeID)
	}

	assignment, err := t.pending, t.pendingErr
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
		assignee := *assigneeID
		if t.householdErr != nil || !t.household.Has(assignee) {
			if assignee, err = memberNamed(ctx, s.groupRepo, chore.GroupID, assignee); err != nil {
				return err
			}
		}
		assignment.UserID = assignee
	}
	// Handed to someone else, or moved to another day: household news.
	change := &models.ChoreTurnChange{
		GroupID: chore.GroupID, ChoreID: choreID, ChangedBy: user.ID,
		AssigneeBefore: &before.UserID, AssigneeAfter: &assignment.UserID, DueAfter: assignment.DueDate,
	}
	switch {
	case assignment.UserID != before.UserID:
		change.Kind = models.ChoreTurnHandedOn
	case assignment.DueDate != nil && (before.DueDate == nil || !assignment.DueDate.Equal(*before.DueDate)):
		change.Kind = models.ChoreTurnRescheduled
	default:
		change = nil
	}
	if assignment.UserID != before.UserID {
		reason := models.HandedGiven
		if assignment.UserID == user.ID {
			reason = models.HandedTaken
		}
		from := before.UserID
		assignment.HandedFrom, assignment.HandedReason = &from, &reason
		// Handed back: it is simply theirs again.
		if before.HandedFrom != nil && *before.HandedFrom == assignment.UserID {
			assignment.HandedFrom, assignment.HandedReason = nil, nil
		}
	}
	// Whoever takes a turn has done their own next one, which goes to
	// whoever had this one: a swap, not a turn on top.
	if assignment.UserID != before.UserID && takesTurns(chore) && t.stateErr == nil && t.state != nil {
		choreschedule.SwapTurns(t.state.MemberOrder, before.UserID, assignment.UserID)
		err = s.choreRepo.HandTurnOn(ctx, assignment, t.state, change)
	} else {
		err = s.choreRepo.UpdateAssignment(ctx, assignment, change)
	}
	if err != nil {
		return fmt.Errorf("failed to reschedule assignment: %w", err)
	}
	s.publishChore("chore:rescheduled", chore.GroupID, choreID)
	return nil
}

// takesTurns reports whether a chore goes round in an order of its own,
// which two people can swap places in.
func takesTurns(chore *models.Chore) bool {
	return chore.AssignmentType == choreschedule.AssignRoundRobin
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
	var assignments []models.ChoreAssignment
	t, err := s.turnFor(ctx, user, choreID, func(ctx context.Context) (err error) {
		if assignments, err = s.choreRepo.ListAssignments(ctx, choreID, 100, 0); err != nil {
			return fmt.Errorf("failed to list assignments: %w", err)
		}
		return nil
	})
	if err != nil {
		return err
	}
	chore := t.chore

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
	if turn != nil && *turn != latestFinished.ID || chore.PlanID != nil && t.pendingErr == nil {
		return &api.ConflictError{Message: "that turn of the chore has moved on"}
	}
	// An unassigned chore's executions are records, not turns: undoing one
	// removes it, completion and all, rather than handing the chore to
	// whoever had done it.
	if chore.AssignmentType == "no-assignment" {
		if err := s.choreRepo.TakeBackExecution(ctx, latestFinished.ID); err != nil {
			return fmt.Errorf("failed to remove execution: %w", err)
		}
		s.publishChore("chore:rescheduled", chore.GroupID, choreID)
		return nil
	}

	// Finishing it started the next turn, which goes, and whose holder is up
	// next again.
	successor, state := t.pending, t.state
	switch {
	case errors.Is(t.pendingErr, pgx.ErrNoRows):
		successor = nil
	case t.pendingErr != nil:
		return fmt.Errorf("failed to get pending assignment: %w", t.pendingErr)
	case t.stateErr != nil:
		return fmt.Errorf("failed to get rotation state: %w", t.stateErr)
	default:
		state.CurrentIndex = indexOfUUID(state.MemberOrder, successor.UserID)
	}
	// Someone who had done another's turn changed places with them.
	if by := latestFinished.CompletedBy; by != nil && *by != latestFinished.UserID && successor != nil && takesTurns(chore) {
		choreschedule.SwapTurns(state.MemberOrder, latestFinished.UserID, *by)
	}
	latestFinished.Status = "pending"
	latestFinished.CompletedAt = nil
	if err := s.choreRepo.UndoTurn(ctx, latestFinished, successor, state); err != nil {
		if errors.Is(err, repositories.ErrTurnMovedOn) {
			return &api.ConflictError{Message: "that turn of the chore has moved on"}
		}
		return fmt.Errorf("failed to restore assignment: %w", err)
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
	var assignments []models.ChoreAssignment
	err := trip.Together(ctx, func(ctx context.Context) error {
		_, err := s.GetChore(ctx, user, choreID)
		return err
	}, func(ctx context.Context) (err error) {
		assignments, err = s.choreRepo.ListAssignments(ctx, choreID, limit, offset)
		return err
	})
	if err != nil {
		return nil, err
	}
	return assignments, nil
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
	var completion *models.ChoreCompletion
	if !skipped {
		completion = &models.ChoreCompletion{CompletedBy: userID, CompletedAt: now, Notes: notes}
	}
	if err := s.choreRepo.RecordExecution(ctx, assignment, completion); err != nil {
		return fmt.Errorf("failed to record unassigned execution: %w", err)
	}
	return nil
}

// planRotation picks the next turn, assigned at [now] and due by the
// chore's rule counted from [dueFrom], and the rotation after it: nil, nil for
// a chore that is not handed out. completedUserID is the user whose completion
// (not skip) is recorded with it (see pickAssignee).
func planRotation(chore *models.Chore, state *models.ChoreRotationState, household *choreschedule.Household, now, dueFrom time.Time, completedUserID *uuid.UUID) (*models.ChoreRotationState, *models.ChoreAssignment, error) {
	dueDate := nextDue(dueFrom, chore)
	if dueDate != nil && dueFrom.Equal(now) && choreschedule.JustDone(ruleOf(chore), chore.Name, now, *dueDate) {
		dueDate = nextDue(dueDate.In(now.Location()), chore)
	}
	due := now
	if dueDate != nil {
		due = dueDate.In(now.Location())
	}
	assigneeID, nextIndex, err := pickAssignee(chore, state, household, completedUserID, now, due)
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
		DueDate:    dueDate,
		AssignedAt: now,
	}
	return state, next, nil
}

// pickAssignee gives out a chore's turn due on [due] by its assignment type
// (choreschedule.PickAssignee): someone away that day is passed over, and
// "whoever has done least" weighs the effort each member did against their
// share of the work done while they were home. completedUserID is whoever is completing the pending turn
// right now, counted as done though its row is still pending.
func pickAssignee(chore *models.Chore, state *models.ChoreRotationState, household *choreschedule.Household, completedUserID *uuid.UUID, now, due time.Time) (*uuid.UUID, int, error) {
	if chore.AssignmentType == choreschedule.AssignNone {
		return nil, state.CurrentIndex, nil
	}
	if len(state.MemberOrder) == 0 {
		return nil, state.CurrentIndex, &api.ValidationError{Field: "member_order", Message: "no members in rotation"}
	}
	ledger := household.Ledger(now)
	if completedUserID != nil {
		ledger.Add(*completedUserID, now, choreEffort(chore))
	}
	chosen, nextIndex := choreschedule.PickAssignee(chore.AssignmentType, state.MemberOrder, state.CurrentIndex, ledger.SharesFor(chore.ID), ledger.AwayOn(due))
	return &chosen, nextIndex, nil
}

// turnForCurrentIndex is a turn for the member the rotation, which has some,
// stands at, and moves it on.
func turnForCurrentIndex(chore *models.Chore, state *models.ChoreRotationState, now time.Time) *models.ChoreAssignment {
	turn := &models.ChoreAssignment{
		ChoreID:    chore.ID,
		UserID:     state.MemberOrder[state.CurrentIndex],
		Status:     "pending",
		AssignedAt: now,
		DueDate:    nextDue(now, chore),
	}
	state.CurrentIndex = (state.CurrentIndex + 1) % len(state.MemberOrder)
	return turn
}

// rebuildChorePageSize is the repository's largest page, so even a household
// with hundreds of chores is rebuilt in a few reads.
const rebuildChorePageSize = 500

// RebuildMemberOrdersForGroup brings every chore rotation in a group in line
// with its current members. The group service calls it whenever someone joins
// or leaves, so a chore created before a member joined still reaches them.
// Members who stay keep their place, newcomers join the end of the order, and
// members who left drop out; the person due next stays due next (see
// choreschedule.Reconcile). A chore limited to named members only ever admits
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

		order, index := choreschedule.Reconcile(state.MemberOrder, state.CurrentIndex, rotationMembers(members, chore.AssignmentConfig))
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

// rotationMembers lists the active members a chore rotates through.
func rotationMembers(members []models.GroupMembership, allowed []uuid.UUID) []uuid.UUID {
	ids := make([]uuid.UUID, len(members))
	for i, m := range members {
		ids[i] = m.UserID
	}
	return choreschedule.Eligible(ids, allowed)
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
	var today time.Time
	var away, over []models.MemberAway
	early := anyToday()
	err := trip.Together(ctx,
		func(ctx context.Context) error {
			now, err := s.householdNow(ctx, groupID)
			today = choreschedule.Day(now)
			return err
		},
		func(ctx context.Context) (err error) {
			away, err = s.choreRepo.ListMemberAway(ctx, groupID, early)
			return err
		},
		func(ctx context.Context) (err error) {
			if ended {
				over, err = s.choreRepo.ListEndedAwayOf(ctx, groupID, user.ID, early.AddDate(0, 0, -awayEndedWindow), early.AddDate(0, 0, 2))
			}
			return err
		})
	if err != nil {
		return nil, err
	}
	// Read with a day to spare, before the household's own today was known.
	from, first := today.Format(time.DateOnly), today.AddDate(0, 0, -awayEndedWindow).Format(time.DateOnly)
	away = slices.DeleteFunc(away, func(a models.MemberAway) bool { return a.EndsOn < from })
	over = slices.DeleteFunc(over, func(a models.MemberAway) bool { return a.EndsOn < first || a.EndsOn >= from })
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
	days := choreschedule.DateRange{Start: start, End: end}
	// Household news (plans/072 ripples): each housemate's app tells it once
	// in the features it changes.
	passed, err := s.choreRepo.SetMemberAway(ctx, groupID, user.ID, days, models.HouseholdChange{
		GroupID: groupID, Kind: models.HouseholdChangeMemberAway, ActorID: user.ID,
		TargetUserID: &user.ID, Detail: start.Format(time.DateOnly), DueOn: &end,
	}, func(held []repositories.HeldTurn, household *choreschedule.Household) ([]repositories.PassedTurn, error) {
		if err := awayRefusal(days, choreschedule.Day(nowIn(household))); err != nil {
			return nil, err
		}
		return turnsToPass(user.ID, days, held, household), nil
	})
	if err != nil {
		return nil, err
	}
	for _, choreID := range passed {
		s.publishChore("chore:updated", groupID, choreID)
	}
	s.publishStay(groupID, user.ID)
	return &models.MemberAway{UserID: user.ID, StartsOn: startsOn, EndsOn: endsOn}, nil
}

// awayRefusal says why someone cannot be away on days, nil when they can.
func awayRefusal(days choreschedule.DateRange, today time.Time) error {
	switch {
	case days.End.Before(days.Start):
		return &api.ValidationError{Field: "ends_on", Message: "ends_on must not be before starts_on"}
	case days.End.Before(today):
		return &api.ValidationError{Field: "ends_on", Message: "that time away is already over"}
	case days.Start.Before(today.AddDate(0, 0, -choreschedule.FairnessWindowDays)):
		return &api.ValidationError{Field: "starts_on", Message: "starts_on is too far back"}
	case days.End.Sub(days.Start) > maxAwayDays*24*time.Hour:
		return &api.ValidationError{Field: "ends_on", Message: fmt.Sprintf("time away is at most %d days", maxAwayDays)}
	}
	return nil
}

// ClearAway ends the member's time away: they are home from today.
func (s *ChoreService) ClearAway(ctx context.Context, user *models.User, groupID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	if err := s.requireMembership(ctx, user.ID, groupID); err != nil {
		return err
	}
	if err := s.choreRepo.ClearMemberAway(ctx, groupID, user.ID); err != nil {
		return err
	}
	s.publishStay(groupID, user.ID)
	return nil
}

// publishStay tells open apps that a member's time away changed, with the
// event for a last day (D-62): apps already read members and news again on it.
func (s *ChoreService) publishStay(groupID, userID uuid.UUID) {
	publishStay(s.hub, groupID, userID)
}

// turnsAfterStay is who takes a temporary member's open turns due after their
// last day.
func turnsAfterStay(userID uuid.UUID, leavesOn time.Time) repositories.PickTurns {
	return func(held []repositories.HeldTurn, household *choreschedule.Household) ([]repositories.PassedTurn, error) {
		return turnsToPass(userID, choreschedule.AfterDay(leavesOn), held, household), nil
	}
}

// turnsToPass gives each of the open turns [userID] holds that is due while
// they are away to the housemate the chore would pick for that day, keeping
// its due date, so nothing waits for them and goes overdue.
func turnsToPass(userID uuid.UUID, away choreschedule.DateRange, held []repositories.HeldTurn, household *choreschedule.Household) (pass []repositories.PassedTurn) {
	now := nowIn(household)
	for _, h := range held {
		if h.Turn.DueDate == nil || len(h.Rotation.MemberOrder) == 0 {
			continue
		}
		due := h.Turn.DueDate.In(now.Location())
		if !away.Contains(due) {
			continue
		}
		to, next, err := pickAssignee(&h.Chore, &h.Rotation, household, nil, now, due)
		if err != nil || to == nil || *to == userID {
			continue
		}
		pass = append(pass, repositories.PassedTurn{Turn: h.Turn.ID, Chore: h.Chore.ID, To: *to, Next: next})
		// The next one is picked with this one theirs.
		for i := range household.Open {
			if household.Open[i].Chore == h.Chore.ID {
				household.Open[i].By = *to
			}
		}
	}
	return pass
}

// nowIn is the current instant in the household's time zone.
func nowIn(household *choreschedule.Household) time.Time {
	return time.Now().In(householdtime.Location(household.Zone))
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
	return choreschedule.NextDueForRule(from, ruleOf(chore))
}

func ruleOf(chore *models.Chore) choreschedule.Rule {
	return choreschedule.Rule{
		Frequency:     chore.Frequency,
		Interval:      chore.PeriodInterval,
		PeriodConfig:  chore.PeriodConfig,
		StartDate:     chore.StartDate,
		TrackDateOnly: chore.TrackDateOnly,
		Rollover:      chore.Rollover,
	}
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
	chore, subtasks, err := s.choreWithSubtasks(ctx, user, subtask.ChoreID)
	if err != nil {
		return nil, err
	}
	if subtask.Title == "" {
		return nil, &api.ValidationError{Field: "title", Message: "subtask title is required"}
	}
	subtask.Position = len(subtasks)
	if err := s.choreRepo.CreateSubtask(ctx, subtask); err != nil {
		return nil, fmt.Errorf("failed to create subtask: %w", err)
	}
	s.publishChore("chore:subtask_created", chore.GroupID, subtask.ChoreID)
	return subtask, nil
}

// UpdateSubtask applies the fields set in changes to a subtask. A tick is the
// user's, made at changes.At (now, when it names no time of the past week).
func (s *ChoreService) UpdateSubtask(ctx context.Context, user *models.User, subtaskID uuid.UUID, changes models.SubtaskChanges) (*models.ChoreSubtask, error) {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return nil, err
	}
	_, chore, err := s.subtaskWithChore(ctx, user, subtaskID)
	if err != nil {
		return nil, err
	}
	if changes.Title != nil && *changes.Title == "" {
		return nil, &api.ValidationError{Field: "title", Message: "subtask title is required"}
	}
	if p := changes.Position; p != nil && (*p < 0 || *p > math.MaxInt32) {
		return nil, &api.ValidationError{Field: "position", Message: "position is out of range"}
	}
	at := changes.At
	changes.By, changes.At = user.ID, finishedAt(time.Now(), &changes.At)
	subtask, err := s.choreRepo.UpdateSubtask(ctx, subtaskID, changes)
	if errors.Is(err, repositories.ErrTurnMovedOn) && chore.PlanID != nil && changes.Completed != nil {
		if at.IsZero() || at.After(changes.At) {
			at = changes.At
		}
		if subtask, err = s.tickInArea(ctx, chore, subtaskID, changes, at); err != nil {
			return nil, err
		}
	}
	if errors.Is(err, repositories.ErrTurnMovedOn) {
		return nil, &api.ConflictError{Message: "that turn of the chore is already done"}
	}
	if err != nil {
		return nil, fmt.Errorf("failed to update subtask: %w", err)
	}
	s.publishChore("chore:subtask_updated", chore.GroupID, chore.ID)
	return subtask, nil
}

// Thank says thanks for a done turn of a chore, or takes that back; again is
// the same as once.
func (s *ChoreService) Thank(ctx context.Context, user *models.User, choreID, turnID uuid.UUID, thanks bool) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	var chore *models.Chore
	var turn *models.ChoreAssignment
	err := trip.Together(ctx, func(ctx context.Context) (err error) {
		chore, err = s.GetChore(ctx, user, choreID)
		return err
	}, func(ctx context.Context) (err error) {
		turn, err = s.choreRepo.GetTurnOf(ctx, choreID, turnID)
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.NotFoundError{Resource: "turn", ID: turnID.String()}
		}
		return err
	})
	if err != nil {
		return err
	}
	switch {
	case !thanks:
		err = s.choreRepo.TakeThanksBack(ctx, turnID, user.ID)
	case turn.CompletedBy == nil:
		return &api.ConflictError{Message: "that turn of the chore is not done"}
	case *turn.CompletedBy == user.ID:
		return &api.ValidationError{Message: "nobody thanks themselves"}
	default:
		err = s.choreRepo.GiveThanks(ctx, choreID, turnID, user.ID)
	}
	if err != nil {
		return fmt.Errorf("failed to keep the thanks: %w", err)
	}
	s.publishChore("chore:thanks", chore.GroupID, choreID)
	return nil
}

// DeleteSubtask deletes a subtask.
func (s *ChoreService) DeleteSubtask(ctx context.Context, user *models.User, subtaskID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	existing, chore, err := s.subtaskWithChore(ctx, user, subtaskID)
	if err != nil {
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
	chore, subtasks, err := s.choreWithSubtasks(ctx, user, choreID)
	if err != nil {
		return err
	}
	for _, id := range subtaskIDs {
		if !slices.ContainsFunc(subtasks, func(own models.ChoreSubtask) bool { return own.ID == id }) {
			return &api.ValidationError{Field: "subtask_ids", Message: "subtask does not belong to chore"}
		}
	}
	if err := s.choreRepo.ReorderSubtasks(ctx, choreID, subtaskIDs); err != nil {
		return err
	}
	s.publishChore("chore:subtasks_reordered", chore.GroupID, choreID)
	return nil
}

// choreWithSubtasks reads a chore of a household user lives in.
func (s *ChoreService) choreWithSubtasks(ctx context.Context, user *models.User, choreID uuid.UUID) (chore *models.Chore, subtasks []models.ChoreSubtask, err error) {
	err = trip.Together(ctx, func(ctx context.Context) (err error) {
		chore, err = s.GetChore(ctx, user, choreID)
		return err
	}, func(ctx context.Context) (err error) {
		if subtasks, err = s.choreRepo.ListSubtasksByChore(ctx, choreID); err != nil {
			return fmt.Errorf("failed to list subtasks: %w", err)
		}
		return nil
	})
	return chore, subtasks, err
}

// subtaskWithChore reads a subtask in a household user lives in.
func (s *ChoreService) subtaskWithChore(ctx context.Context, user *models.User, subtaskID uuid.UUID) (subtask *models.ChoreSubtask, chore *models.Chore, err error) {
	err = trip.Together(ctx, func(ctx context.Context) (err error) {
		if subtask, err = s.choreRepo.GetSubtaskByID(ctx, subtaskID); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return &api.NotFoundError{Resource: "subtask", ID: subtaskID.String()}
			}
			return fmt.Errorf("failed to get subtask: %w", err)
		}
		return nil
	}, func(ctx context.Context) (err error) {
		if chore, err = s.choreRepo.GetChoreOfSubtask(ctx, subtaskID); err != nil {
			return fmt.Errorf("failed to get chore: %w", err)
		}
		return s.requireMembership(ctx, user.ID, chore.GroupID)
	})
	return subtask, chore, err
}

// AddSuppliesToList creates list items from a chore's supplies on a specified list.
func (s *ChoreService) AddSuppliesToList(ctx context.Context, user *models.User, choreID uuid.UUID, listID uuid.UUID) error {
	if err := s.requireActiveVerifiedUser(user); err != nil {
		return err
	}
	var chore *models.Chore
	var list *models.List
	err := trip.Together(ctx, func(ctx context.Context) (err error) {
		if chore, err = s.choreRepo.GetChoreByID(ctx, choreID); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return &api.NotFoundError{Resource: "chore", ID: choreID.String()}
			}
			return fmt.Errorf("failed to get chore: %w", err)
		}
		return s.requireMembership(ctx, user.ID, chore.GroupID)
	}, func(ctx context.Context) (err error) {
		if list, err = s.listRepo.GetListByID(ctx, listID); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return &api.NotFoundError{Resource: "list", ID: listID.String()}
			}
			return fmt.Errorf("failed to get list: %w", err)
		}
		return nil
	})
	if err != nil {
		return err
	}
	if list.GroupID != chore.GroupID {
		return &api.ValidationError{Field: "list_id", Message: "list does not belong to same group"}
	}

	supplies := slices.DeleteFunc(slices.Clone(chore.Supplies), func(supply string) bool { return supply == "" })
	links := s.resolveCanonical.all(ctx, chore.GroupID, supplies)
	items := make([]models.ListItem, len(supplies))
	for i, supply := range supplies {
		// The line says which chore it is for (plans/072 threads).
		items[i] = models.ListItem{
			ListID:          listID,
			Name:            supply,
			Quantity:        1,
			Checked:         false,
			AddedBy:         &user.ID,
			CanonicalItemID: links[i],
			ForChoreID:      &choreID,
		}
	}
	if err := s.listRepo.CreateItems(ctx, items); err != nil {
		return fmt.Errorf("failed to create list items for supplies: %w", err)
	}
	for i := range items {
		publishListItemEvent(s.hub, "list:item_created", list.GroupID, listID, items[i].ID)
	}
	return nil
}
