package repositories

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// The cleaning plan (plans/076). An area is a chore of the plan, and who has
// it in the open week is a turn of that chore; the weeks to come are worked
// out (choreschedule.Cleaning).

var (
	// ErrNotLivingThere: whoever changes a plan does not live in its household.
	ErrNotLivingThere = errors.New("not a member of the plan's household")
	// ErrOtherPlan: the household has a plan already, another one.
	ErrOtherPlan = errors.New("the household has another cleaning plan")
	// ErrNoPlan: there is no such plan, or it was stopped.
	ErrNoPlan = errors.New("no such cleaning plan")
	// ErrWeekOver: the week is over, or no week of the plan starts that day.
	ErrWeekOver = errors.New("no such week of the cleaning plan")
	// ErrNothingToSwap: neither of the two has anything left to do that week.
	ErrNothingToSwap = errors.New("nothing to swap")
)

// SkippedPassed is the skip reason of a turn that nobody ended: its week was
// over, or its day passed and the bins are gone either way.
const SkippedPassed = "passed"

// Cleaning is a household's plan as it was read, with its open week.
type Cleaning struct {
	GroupID uuid.UUID
	// Plan is nil in a household without one. Its Areas, People, NextNo and
	// Away are what is stored; Tell says what the app is told.
	Plan *models.CleaningPlan
	// Household is who lives there and when they are away.
	Household *choreschedule.Household

	stopped    bool // named in a change, and not running
	on, swaps  time.Time
	areas      []cleaningArea // in their order; of a stopped plan those it stopped with
	otherAreas []uuid.UUID    // taken out of the plan
}

// cleaningArea is an area and its turn in the open week.
type cleaningArea struct {
	id      uuid.UUID
	name    string
	since   time.Time
	turn    uuid.UUID // uuid.Nil: none, it came into the plan this week
	status  string
	holders []uuid.UUID
	byHand  bool // given to its holder by somebody
	// Of the week before: whether it was left, and the parts that were done.
	left  bool
	ticks []uuid.UUID
}

const (
	itsOwnGroup  = "$1"
	groupOfPlan  = "(SELECT group_id FROM cleaning_plans WHERE id = $1)"
	planColumns  = "id, group_id, every_weeks, share, everyone, people, next_no, week_on, swaps_on, stopped_at IS NOT NULL"
	areaOfPlan   = "c.plan_id = p.id AND (c.is_active OR p.stopped_at IS NOT NULL AND c.plan_position IS NOT NULL)"
	pendingAreas = "a.status = 'pending' AND a.week_on IS NOT NULL"
)

// CleaningOf reads a household's running plan; the caller sets its Household,
// which it reads beside (RotationOf).
func (r *ChoreRepository) CleaningOf(ctx context.Context, groupID uuid.UUID) (*Cleaning, error) {
	return readCleaning(ctx, r.pool, itsOwnGroup, groupID, uuid.Nil)
}

// WholeCleaning is CleaningOf with its Household.
func (r *ChoreRepository) WholeCleaning(ctx context.Context, groupID uuid.UUID) (*Cleaning, error) {
	return readWholeCleaning(ctx, r.pool, itsOwnGroup, groupID, uuid.Nil)
}

func readWholeCleaning(ctx context.Context, db DBTX, group string, id, named uuid.UUID) (c *Cleaning, err error) {
	var household *choreschedule.Household
	err = atOnce(ctx, db, func(ctx context.Context) (err error) {
		c, err = readCleaning(ctx, db, group, id, named)
		return err
	}, func(ctx context.Context) (err error) {
		household, err = readRotation(ctx, db, group, id)
		return err
	})
	if err != nil {
		return nil, err
	}
	c.Household = household
	return c, nil
}

// readCleaning reads the running plan of the household that group, an SQL
// expression over id ($1), names, and the plan called named when none is
// running.
func readCleaning(ctx context.Context, db DBTX, group string, id, named uuid.UUID) (*Cleaning, error) {
	c := &Cleaning{}
	if group == itsOwnGroup {
		c.GroupID = id
	}
	var found *models.CleaningPlan
	plan := "FROM cleaning_plans p WHERE p.group_id = " + group + " AND (p.stopped_at IS NULL OR p.id = $2) ORDER BY p.stopped_at IS NOT NULL LIMIT 1"
	var swaps []models.CleaningSwap
	err := atOnce(ctx, db,
		func(ctx context.Context) error {
			var p models.CleaningPlan
			err := db.QueryRow(ctx, "SELECT "+planColumns+" "+plan, id, named).Scan(&p.ID, &p.GroupID, &p.EveryWeeks,
				&p.Share, &p.Everyone, &p.People, &p.NextNo, &c.on, &c.swaps, &c.stopped)
			if errors.Is(err, pgx.ErrNoRows) {
				return nil
			}
			if err != nil {
				return fmt.Errorf("read cleaning plan: %w", err)
			}
			found = &p
			return nil
		},
		func(ctx context.Context) error {
			rows, err := db.Query(ctx, `
				SELECT c.id, c.name, c.created_at, `+areaOfPlan+`, t.id, t.status, t.user_id, t.shared_with, t.handed_reason,
					prev.status IS NOT DISTINCT FROM 'skipped', prev.ticks
				FROM (SELECT * `+plan+`) p
				JOIN chores c ON c.plan_id = p.id
				LEFT JOIN chore_assignments t ON t.chore_id = c.id AND t.week_on = p.week_on
				LEFT JOIN LATERAL (
					SELECT status, ticks FROM chore_assignments
					WHERE chore_id = c.id AND week_on < p.week_on
					ORDER BY week_on DESC LIMIT 1
				) prev ON TRUE
				ORDER BY c.plan_position, c.created_at, c.id`, id, named)
			if err != nil {
				return fmt.Errorf("read areas: %w", err)
			}
			defer rows.Close()
			for rows.Next() {
				var a cleaningArea
				var in bool
				var turn, holder *uuid.UUID
				var status, reason *string
				var shared []uuid.UUID
				if err := rows.Scan(&a.id, &a.name, &a.since, &in, &turn, &status, &holder, &shared, &reason, &a.left, &a.ticks); err != nil {
					return fmt.Errorf("read area: %w", err)
				}
				if !in {
					c.otherAreas = append(c.otherAreas, a.id)
					continue
				}
				if turn != nil && status != nil && holder != nil {
					a.turn, a.status, a.holders = *turn, *status, append([]uuid.UUID{*holder}, shared...)
					a.byHand = reason != nil && (*reason == models.HandedGiven || *reason == models.HandedTaken)
				}
				c.areas = append(c.areas, a)
			}
			return rows.Err()
		},
		func(ctx context.Context) error {
			rows, err := db.Query(ctx, `
				SELECT s.id, s.week_on::text, s.a, s.b FROM (SELECT * `+plan+`) p
				JOIN cleaning_swaps s ON s.plan_id = p.id AND s.week_on >= p.week_on
				ORDER BY s.created_at, s.id`, id, named)
			if err != nil {
				return fmt.Errorf("read swaps: %w", err)
			}
			swaps, err = pgx.CollectRows(rows, pgx.RowToStructByPos[models.CleaningSwap])
			if err != nil {
				return fmt.Errorf("read swap: %w", err)
			}
			return nil
		})
	if err != nil {
		return nil, err
	}
	if found != nil {
		c.Plan, c.GroupID, found.Swaps = found, found.GroupID, swaps
		c.dated()
	}
	return c, nil
}

// dated keeps the plan's days as they are told in step with those reckoned
// with.
func (c *Cleaning) dated() {
	c.on, c.swaps = choreschedule.Day(c.on), choreschedule.Day(c.swaps)
	c.Plan.WeekOn, c.Plan.SwapsOn = c.on.Format(time.DateOnly), c.swaps.Format(time.DateOnly)
}

// Now is the time in the household's zone.
func (c *Cleaning) Now() time.Time { return time.Now().In(householdtime.Location(c.Household.Zone)) }

// Schedule is what the weeks to come are worked out from.
func (c *Cleaning) Schedule() choreschedule.Cleaning {
	s := choreschedule.Cleaning{
		Every: c.Plan.EveryWeeks, Share: c.Plan.Share, Everyone: c.Plan.Everyone, People: c.Plan.People,
		NextNo: c.Plan.NextNo, Areas: len(c.areas), Swaps: c.swaps, Swapped: map[string][]choreschedule.Swap{},
	}
	for _, w := range c.Plan.Swaps {
		s.Swapped[w.WeekOn] = append(s.Swapped[w.WeekOn], choreschedule.Swap{A: w.A, B: w.B})
	}
	return s
}

// AreaIDs are the areas in their order.
func (c *Cleaning) AreaIDs() []uuid.UUID {
	ids := make([]uuid.UUID, len(c.areas))
	for i, a := range c.areas {
		ids[i] = a.id
	}
	return ids
}

// Tell is the plan as the app is told it. parts are the household's subtasks.
func (c *Cleaning) Tell(parts []models.ChoreSubtask) *models.CleaningPlan {
	if c.Plan == nil {
		return nil
	}
	p := *c.Plan
	p.People, p.NextNo = c.Schedule().Order(c.Household.Living())
	p.SwapsAt = c.midnight(c.swaps)
	if p.Swaps == nil {
		p.Swaps = []models.CleaningSwap{}
	}
	p.Areas = make([]models.CleaningArea, 0, len(c.areas))
	for _, a := range c.areas {
		area := models.CleaningArea{ID: a.id, Undone: a.left}
		for _, part := range parts {
			if a.left && part.ChoreID == a.id && !slices.Contains(a.ticks, part.ID) &&
				choreschedule.Day(part.CreatedAt).Before(c.on) {
				area.Left = append(area.Left, part.ID)
			}
		}
		p.Areas = append(p.Areas, area)
	}
	p.Away = []models.MemberAway{}
	for id, days := range c.Household.Aways() {
		for _, d := range days {
			if !d.End.Before(c.on) {
				p.Away = append(p.Away, models.MemberAway{UserID: id, StartsOn: d.Start.Format(time.DateOnly), EndsOn: d.End.Format(time.DateOnly)})
			}
		}
	}
	slices.SortFunc(p.Away, func(a, b models.MemberAway) int {
		if a.StartsOn != b.StartsOn {
			return cmpString(a.StartsOn, b.StartsOn)
		}
		return slices.Compare(a.UserID[:], b.UserID[:])
	})
	return &p
}

// OwnWeek is what somebody has of the plan in one of its weeks: their areas,
// and the turn at the first of them.
type OwnWeek struct {
	Starts     time.Time // midnight in the household's zone
	Area, Turn uuid.UUID
	Names      []string
	Done       bool
}

// WeeksOf are the weeks that begin in [from, end) in which id has an area,
// the open one as it was handed out and later ones as they are to be.
func (c *Cleaning) WeeksOf(id uuid.UUID, from, end time.Time) (weeks []OwnWeek) {
	if c.Plan == nil || c.stopped {
		return nil
	}
	add := func(on time.Time, holds func(i int) (bool, bool)) {
		w := OwnWeek{Starts: c.midnight(on), Done: true}
		if w.Starts.Before(from) || !w.Starts.Before(end) {
			return
		}
		for i, a := range c.areas {
			mine, done := holds(i)
			if !mine {
				continue
			}
			if len(w.Names) == 0 {
				w.Area, w.Turn = a.id, choreschedule.WeekTurn(a.id, on)
			}
			w.Names, w.Done = append(w.Names, a.name), w.Done && done
		}
		if len(w.Names) > 0 {
			weeks = append(weeks, w)
		}
	}
	add(c.on, func(i int) (bool, bool) {
		return slices.Contains(c.areas[i].holders, id), c.areas[i].status == "completed"
	})
	s, living, away := c.Schedule(), c.Household.Living(), c.Household.Aways()
	for ahead := 1; ahead <= 60; ahead++ {
		week := s.Week(ahead, living, away)
		if !c.midnight(week.On).Before(end) {
			break
		}
		add(week.On, func(i int) (bool, bool) { return slices.Contains(week.Holders[i], id), false })
	}
	return weeks
}

func cmpString(a, b string) int {
	switch {
	case a < b:
		return -1
	case a > b:
		return 1
	}
	return 0
}

// Due reports whether the plan's week is over, or an area is nobody's who
// lives there: TurnOver has something to do.
func (c *Cleaning) Due() bool {
	if c.Plan == nil || c.stopped || c.Household == nil || len(c.Household.Members) == 0 {
		return false
	}
	if !c.swaps.After(choreschedule.Day(c.Now())) {
		return true
	}
	return slices.ContainsFunc(c.areas, func(a cleaningArea) bool {
		return a.status == "pending" && slices.ContainsFunc(a.holders, func(id uuid.UUID) bool { return !c.Household.Has(id) }) || c.lost(a)
	})
}

// lost: an area that was in the plan as the week began and has no turn in it.
func (c *Cleaning) lost(a cleaningArea) bool {
	return a.turn == uuid.Nil && choreschedule.Day(a.since.In(c.Now().Location())).Before(c.on)
}

// turnOver brings the open week in line with today and with who lives there,
// in c and with what it answers.
func (c *Cleaning) turnOver() []trip.Statement {
	if !c.Due() {
		return nil
	}
	now, living, away := c.Now(), c.Household.Living(), c.Household.Aways()
	today := choreschedule.Day(now)
	weeks, _ := choreschedule.Passed(c.swaps, today, c.Plan.EveryWeeks)
	if weeks == 0 {
		return c.handOn(func(id uuid.UUID) bool { return !c.Household.Has(id) }, models.HandedLeaving)
	}
	s := c.Schedule()
	week := s.Week(weeks, living, away)
	ended := c.swaps
	c.Plan.People, c.Plan.NextNo = s.Order(living)
	c.Plan.NextNo += weeks
	c.on, c.swaps = week.On, week.Until
	c.dated()
	writes := []trip.Statement{{SQL: `
		WITH over AS (
			UPDATE chore_assignments a
			SET status = 'skipped', skip_reason = $2, completed_at = LEAST($3::timestamptz, now()),
				ticks = COALESCE((SELECT array_agg(s.id) FROM chore_subtasks s WHERE s.chore_id = a.chore_id AND s.completed), '{}')
			FROM chores c
			WHERE c.id = a.chore_id AND c.plan_id = $1 AND ` + pendingAreas + `
			RETURNING a.chore_id
		)
		UPDATE chore_subtasks s SET completed = FALSE, updated_at = now()
		FROM over WHERE s.chore_id = over.chore_id AND s.completed`,
		Args: []any{c.Plan.ID, SkippedPassed, c.midnight(ended)}}, {SQL: `
		UPDATE cleaning_plans SET people = $2, next_no = $3, week_on = $4, swaps_on = $5, updated_at = now() WHERE id = $1`,
		Args: []any{c.Plan.ID, c.Plan.People, c.Plan.NextNo, c.on, c.swaps}}}
	for i := range c.areas {
		writes = append(writes, c.giving(&c.areas[i], week.Holders[i], week.Covering[i]))
	}
	return writes
}

// giving hands an area to its holders for the open week.
func (c *Cleaning) giving(a *cleaningArea, holders []uuid.UUID, covering uuid.UUID) trip.Statement {
	a.turn, a.status, a.holders, a.byHand = choreschedule.WeekTurn(a.id, c.on), "pending", holders, false
	var from *uuid.UUID
	var reason *string
	if covering != uuid.Nil {
		away := models.HandedAway
		from, reason = &covering, &away
	}
	return trip.Statement{SQL: `
		INSERT INTO chore_assignments (id, chore_id, user_id, shared_with, status, due_date, assigned_at, week_on, handed_from, handed_reason)
		VALUES ($1, $2, $3, $4, 'pending', $5, now(), $6, $7, $8)
		ON CONFLICT DO NOTHING`,
		Args: []any{a.turn, a.id, holders[0], holders[1:], c.lastDay(), c.on, from, reason}}
}

// handOn gives what is still to do of the areas that people who are gone have
// to those who are there. reason says why they are gone.
func (c *Cleaning) handOn(gone func(uuid.UUID) bool, reason string) (writes []trip.Statement) {
	today := choreschedule.Day(c.Now())
	people, _ := c.Schedule().Order(c.Household.Living())
	away := choreschedule.AwayIn(people, c.Household.Aways(), latest(c.on, today), c.swaps)
	if len(away) == len(people) {
		away = nil // Nobody is home: somebody has it all the same.
	}
	holders, settled := make([][]uuid.UUID, len(c.areas)), make([]bool, len(c.areas))
	missing := map[uuid.UUID]bool{}
	for id := range away {
		missing[id] = true
	}
	for i, a := range c.areas {
		holders[i] = a.holders
		if c.lost(a) {
			holders[i] = []uuid.UUID{uuid.Nil}
			missing[uuid.Nil] = true
			continue
		}
		settled[i] = a.status != "pending" || !slices.ContainsFunc(a.holders, gone) ||
			a.byHand && reason == models.HandedAway
		for _, id := range a.holders {
			if gone(id) {
				missing[id] = true
			}
		}
	}
	now, covering := choreschedule.Covered(holders, people, missing, settled)
	for i := range c.areas {
		a := &c.areas[i]
		switch {
		case settled[i] || slices.Equal(now[i], holders[i]):
		case a.turn == uuid.Nil:
			writes = append(writes, c.giving(a, now[i], uuid.Nil))
		default:
			a.holders = now[i]
			var from *uuid.UUID
			var why *string
			if covering[i] != uuid.Nil {
				from, why = &covering[i], &reason
			}
			writes = append(writes, holding(a, from, why))
		}
	}
	return writes
}

// holding writes who has an area now, who it came from and why.
func holding(a *cleaningArea, from *uuid.UUID, reason *string) trip.Statement {
	return trip.Statement{SQL: `
		UPDATE chore_assignments SET user_id = $2, shared_with = $3, handed_from = $4, handed_reason = $5,
			reminder_sent_at = NULL, reminder_claimed_at = NULL
		WHERE id = $1 AND status = 'pending'`,
		Args: []any{a.turn, a.holders[0], a.holders[1:], from, reason}}
}

func latest(a, b time.Time) time.Time {
	if a.After(b) {
		return a
	}
	return b
}

// midnight is when day begins in the household.
func (c *Cleaning) midnight(day time.Time) time.Time {
	return time.Date(day.Year(), day.Month(), day.Day(), 0, 0, 0, 0, householdtime.Location(c.Household.Zone))
}

// lastDay is when the open week's areas are due.
func (c *Cleaning) lastDay() time.Time { return c.midnight(c.swaps.AddDate(0, 0, -1)) }

// relieving gives on what is still to do of someone's areas when they are
// away for most of what is left of the week, and answers which. It says
// nothing in a week that is over: the next one is given out anew.
func (c *Cleaning) relieving(id uuid.UUID, reason string) (areas []uuid.UUID, writes []trip.Statement) {
	if c.Plan == nil || c.stopped || !c.swaps.After(choreschedule.Day(c.Now())) ||
		!choreschedule.AwayMost(c.Household.Aways()[id], latest(c.on, choreschedule.Day(c.Now())), c.swaps) {
		return nil, nil
	}
	for _, a := range c.areas {
		if a.status == "pending" && slices.Contains(a.holders, id) {
			areas = append(areas, a.id)
		}
	}
	if len(areas) == 0 {
		return nil, nil
	}
	return areas, c.handOn(func(who uuid.UUID) bool { return who == id }, reason)
}

// change holds the household that group names over id, reads its plan and
// saves what decide makes of it, after what TurnOver would have done. It
// answers whether there was anything to save.
func (r *ChoreRepository) change(ctx context.Context, group string, id, named uuid.UUID, decide func(*Cleaning) ([]trip.Statement, error)) (bool, error) {
	var c *Cleaning
	lock := trip.Statement{SQL: "SELECT 1 FROM groups WHERE id = " + group + " FOR UPDATE", Args: []any{id}}
	tx, err := hold(ctx, r.pool, []trip.Statement{lock}, func(tx pgx.Tx) []func(context.Context) error {
		return []func(context.Context) error{func(ctx context.Context) (err error) {
			c, err = readWholeCleaning(ctx, tx, group, id, named)
			return err
		}}
	})
	if err != nil {
		return false, fmt.Errorf("hold cleaning plan: %w", err)
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	writes := c.turnOver()
	more, err := decide(c)
	if err != nil {
		return false, err
	}
	if writes = append(writes, more...); len(writes) == 0 {
		return false, nil
	}
	return true, trip.Finish(ctx, tx, writes...)
}

// asked refuses someone who does not live in the household.
func (c *Cleaning) asked(ctx context.Context, by uuid.UUID) error {
	if !c.Household.Has(by) || !inGroupScope(ctx, c.GroupID) {
		return ErrNotLivingThere
	}
	return nil
}

// TurnOver opens the week that has begun and gives on the areas of people who
// have left. It reports whether there was anything to do.
func (r *ChoreRepository) TurnOver(ctx context.Context, groupID uuid.UUID) (turned bool, err error) {
	return r.change(ctx, itsOwnGroup, groupID, uuid.Nil, func(*Cleaning) ([]trip.Statement, error) { return nil, nil })
}

// SaveCleaningPlan makes a plan with id for a household, changes it, or starts one
// that was stopped again. It answers whether it is new.
func (r *ChoreRepository) SaveCleaningPlan(ctx context.Context, by, groupID, id uuid.UUID, to models.CleaningPlanChanges) (made bool, err error) {
	_, err = r.change(ctx, itsOwnGroup, groupID, id, func(c *Cleaning) ([]trip.Statement, error) {
		if err := c.asked(ctx, by); err != nil {
			return nil, err
		}
		if c.Plan != nil && c.Plan.ID != id {
			return nil, ErrOtherPlan
		}
		var writes []trip.Statement
		made = c.Plan == nil
		again := c.stopped
		switch {
		case made:
			if to.EveryWeeks == nil || to.WeekOn == nil || to.SwapsOn == nil || len(to.People) == 0 || len(to.Areas) == 0 {
				return nil, ErrNoPlan
			}
			c.Plan = &models.CleaningPlan{ID: id, GroupID: groupID, Everyone: true, NextNo: 1}
			c.on, c.swaps = *to.WeekOn, *to.SwapsOn
			writes = append(writes, trip.Statement{SQL: `
				INSERT INTO cleaning_plans (id, group_id, people, week_on, swaps_on, created_by) VALUES ($1, $2, '{}', $3, $4, $5)`,
				Args: []any{id, groupID, c.on, c.swaps, by}}, householdChanged(models.HouseholdChange{
				GroupID: groupID, Kind: models.HouseholdChangeCleaningStarted, ActorID: by,
			}))
		case again:
			c.stopped = false
			writes = append(writes,
				trip.Statement{SQL: `UPDATE cleaning_plans SET stopped_at = NULL WHERE id = $1`, Args: []any{id}},
				trip.Statement{SQL: `UPDATE chores SET is_active = TRUE, updated_at = now() WHERE plan_id = $1 AND plan_position IS NOT NULL`, Args: []any{id}},
				trip.Statement{SQL: `UPDATE chores SET is_active = FALSE, updated_at = now() WHERE rests_in = $1`, Args: []any{id}},
				planNewsTakenBack(groupID, by, models.HouseholdChangeCleaningStopped))
			writes = append(writes, c.turnOver()...)
		default:
			writes = append(writes, planChanged(groupID, by))
		}
		c.become(to)
		writes = append(writes, trip.Statement{SQL: `
			UPDATE cleaning_plans SET every_weeks = $2, share = $3, everyone = $4, people = $5, next_no = $6, swaps_on = $7, updated_at = now()
			WHERE id = $1`, Args: []any{id, c.Plan.EveryWeeks, c.Plan.Share, c.Plan.Everyone, c.Plan.People, c.Plan.NextNo, c.swaps}})
		if to.EveryWeeks != nil || to.SwapsOn != nil {
			writes = append(writes,
				trip.Statement{SQL: `UPDATE chores SET period_interval = $2 WHERE plan_id = $1`, Args: []any{id, c.Plan.EveryWeeks}},
				trip.Statement{SQL: `
					UPDATE chore_assignments a SET due_date = $2 FROM chores c
					WHERE c.id = a.chore_id AND c.plan_id = $1 AND a.week_on = $3 AND a.status = 'pending'`, Args: []any{id, c.lastDay(), c.on}})
		}
		areas, err := c.reshaped(to)
		if err != nil {
			return nil, err
		}
		writes = append(writes, areas...)
		if made {
			people := c.Plan.People
			away := choreschedule.AwayIn(people, c.Household.Aways(), latest(c.on, choreschedule.Day(c.Now())), c.swaps)
			now, covering := choreschedule.Covered(choreschedule.Holders(people, len(c.areas), c.Plan.NextNo-1, c.Plan.Share), people, away, nil)
			for i := range c.areas {
				writes = append(writes, c.giving(&c.areas[i], now[i], covering[i]))
			}
		}
		if len(to.Takes) > 0 {
			writes = append(writes, trip.Statement{SQL: `
				UPDATE chores SET rests_in = $1, is_active = FALSE, updated_at = now()
				WHERE id = ANY($2) AND group_id = $3 AND plan_id IS NULL`, Args: []any{id, to.Takes, groupID}})
		}
		if len(c.areas) == 0 {
			writes = append(writes, c.stopping()...)
		}
		return writes, nil
	})
	return made, err
}

// become takes the settings of to that the plan can have.
func (c *Cleaning) become(to models.CleaningPlanChanges) {
	p := c.Plan
	if to.EveryWeeks != nil {
		p.EveryWeeks = *to.EveryWeeks
	}
	if to.Share != nil {
		p.Share = *to.Share
	}
	if to.Everyone != nil {
		p.Everyone = *to.Everyone
	}
	if to.NextNo != nil {
		p.NextNo = *to.NextNo
	}
	if to.SwapsOn != nil {
		c.swaps = *to.SwapsOn
		// Said on a phone that was offline until after that day.
		for today := choreschedule.Day(c.Now()); len(c.areas) > 0 && !c.swaps.After(today); {
			c.swaps = c.swaps.AddDate(0, 0, 7)
		}
	}
	if to.People != nil {
		people := []uuid.UUID{}
		for _, id := range to.People {
			if c.Household.Has(id) && !slices.Contains(people, id) {
				people = append(people, id)
			}
		}
		if len(people) == 0 {
			people, p.Everyone = c.Household.Living(), true
		}
		p.People = people
	}
	c.dated()
}

// reshaped adds, changes and takes out areas and their parts.
func (c *Cleaning) reshaped(to models.CleaningPlanChanges) (writes []trip.Statement, err error) {
	for _, a := range to.Areas {
		known := slices.IndexFunc(c.areas, func(has cleaningArea) bool { return has.id == a.ID })
		if known >= 0 || slices.Contains(c.otherAreas, a.ID) {
			writes = append(writes, trip.Statement{SQL: `
				UPDATE chores SET name = $2, category = $3, plan_position = $4, is_active = TRUE, updated_at = now()
				WHERE id = $1`, Args: []any{a.ID, a.Name, a.Category, a.Position}})
		} else {
			writes = append(writes, trip.Some(ErrOtherPlan, `
				INSERT INTO chores (id, group_id, name, rotation_type, frequency, period_interval, period_config, start_date,
					track_date_only, rollover, assignment_type, assignment_config, is_active, category, plan_id, plan_position, created_at, updated_at)
				VALUES ($1, $2, $3, 'fixed', 'weekly', $4, '{}', $5, TRUE, FALSE, 'round-robin', '{}', TRUE, $6, $7, $8, now(), now())
				ON CONFLICT (id) DO NOTHING`,
				a.ID, c.GroupID, a.Name, c.Plan.EveryWeeks, c.midnight(c.on), a.Category, c.Plan.ID, a.Position))
		}
		if known < 0 {
			c.areas = append(c.areas, cleaningArea{id: a.ID, since: time.Now()})
		}
		for _, part := range a.Parts {
			writes = append(writes, trip.Statement{SQL: `
				INSERT INTO chore_subtasks (id, chore_id, title, completed, position, created_at, updated_at)
				VALUES ($1, $2, $3, FALSE, $4, now(), now())
				ON CONFLICT (id) DO UPDATE SET title = excluded.title, position = excluded.position, updated_at = now()
				WHERE chore_subtasks.chore_id = excluded.chore_id`, Args: []any{part.ID, a.ID, part.Title, part.Position}})
		}
	}
	if len(to.RemovedParts) > 0 {
		writes = append(writes, trip.Statement{SQL: `
			DELETE FROM chore_subtasks s USING chores c WHERE c.id = s.chore_id AND c.plan_id = $1 AND s.id = ANY($2)`,
			Args: []any{c.Plan.ID, to.RemovedParts}})
	}
	if len(to.RemovedAreas) > 0 {
		writes = append(writes, trip.Statement{SQL: `
			UPDATE chores SET is_active = FALSE, plan_position = NULL, updated_at = now() WHERE plan_id = $1 AND id = ANY($2)`,
			Args: []any{c.Plan.ID, to.RemovedAreas}})
		c.areas = slices.DeleteFunc(c.areas, func(a cleaningArea) bool { return slices.Contains(to.RemovedAreas, a.id) })
	}
	return writes, nil
}

// changeOf is change for a plan's own requests: it answers the household that
// changed, uuid.Nil when there was nothing to do.
func (r *ChoreRepository) changeOf(ctx context.Context, planID uuid.UUID, decide func(*Cleaning) ([]trip.Statement, error)) (groupID uuid.UUID, err error) {
	changed, err := r.change(ctx, groupOfPlan, planID, planID, func(c *Cleaning) ([]trip.Statement, error) {
		groupID = c.GroupID
		return decide(c)
	})
	if err != nil || !changed {
		return uuid.Nil, err
	}
	return groupID, nil
}

// StopCleaningPlan ends a plan and wakes the chores that went into it, due today at
// the earliest. Stopped twice is stopped once.
func (r *ChoreRepository) StopCleaningPlan(ctx context.Context, by, id uuid.UUID) (uuid.UUID, error) {
	return r.changeOf(ctx, id, func(c *Cleaning) ([]trip.Statement, error) {
		if c.GroupID == uuid.Nil {
			return nil, ErrNoPlan
		}
		if err := c.asked(ctx, by); err != nil {
			return nil, err
		}
		if c.Plan == nil || c.Plan.ID != id || c.stopped {
			return nil, nil
		}
		// Taken back at once, it was never there.
		news := []trip.Statement{{SQL: `
			INSERT INTO household_changes (group_id, kind, actor_id, title)
			SELECT $1, $3, $2, '' WHERE NOT EXISTS (
				SELECT 1 FROM household_changes WHERE group_id = $1 AND actor_id = $2 AND kind = $4 AND created_at > now() - ` + justNow + `)`,
			Args: []any{c.GroupID, by, models.HouseholdChangeCleaningStopped, models.HouseholdChangeCleaningStarted}},
			planNewsTakenBack(c.GroupID, by, models.HouseholdChangeCleaningStarted)}
		return append(c.stopping(), news...), nil
	})
}

func (c *Cleaning) stopping() []trip.Statement {
	id := c.Plan.ID
	return []trip.Statement{
		{SQL: `UPDATE cleaning_plans SET stopped_at = now(), updated_at = now() WHERE id = $1`, Args: []any{id}},
		{SQL: `UPDATE chores SET is_active = FALSE, updated_at = now() WHERE plan_id = $1 AND is_active`, Args: []any{id}},
		{SQL: `UPDATE chores SET is_active = TRUE, updated_at = now() WHERE rests_in = $1 AND NOT is_active`, Args: []any{id}},
		{SQL: `
			UPDATE chore_assignments a SET due_date = now() FROM chores c
			WHERE c.id = a.chore_id AND c.rests_in = $1 AND a.status = 'pending' AND a.due_date < now()`, Args: []any{id}},
	}
}

// justNow is how long somebody's change of a plan is still the same one to
// the household's feed.
const justNow = "INTERVAL '10 minutes'"

// planChanged tells the household's feed that somebody changed the plan, once
// for changes made one after another.
func planChanged(groupID, by uuid.UUID) trip.Statement {
	return trip.Statement{SQL: `
		INSERT INTO household_changes (group_id, kind, actor_id, title)
		SELECT $1, $3, $2, '' WHERE NOT EXISTS (
			SELECT 1 FROM household_changes
			WHERE group_id = $1 AND actor_id = $2 AND kind IN ($3, $4) AND created_at > now() - ` + justNow + `)`,
		Args: []any{groupID, by, models.HouseholdChangeCleaningChanged, models.HouseholdChangeCleaningStarted}}
}

func planNewsTakenBack(groupID, by uuid.UUID, kind string) trip.Statement {
	return trip.Statement{SQL: `
		DELETE FROM household_changes WHERE group_id = $1 AND actor_id = $2 AND kind = $3 AND created_at > now() - ` + justNow,
		Args: []any{groupID, by, kind}}
}

// SwapWeek has two people change places in the week of a plan that starts on
// weekOn: in the open one with what is still to do.
func (r *ChoreRepository) SwapWeek(ctx context.Context, by, planID, id uuid.UUID, weekOn time.Time, a, b uuid.UUID) (uuid.UUID, error) {
	return r.changeOf(ctx, planID, func(c *Cleaning) ([]trip.Statement, error) {
		if err := c.running(ctx, by, planID); err != nil {
			return nil, err
		}
		if slices.ContainsFunc(c.Plan.Swaps, func(s models.CleaningSwap) bool { return s.ID == id }) {
			return nil, nil
		}
		return c.swapping(by, id, choreschedule.Day(weekOn), a, b)
	})
}

// SwapArea is SwapWeek for whoever knows only the area: the open week's
// holder of it changes places with to, all or nothing. It answers whether
// anything changed: to may have it already.
func (r *ChoreRepository) SwapArea(ctx context.Context, by, area, to uuid.UUID) (bool, error) {
	return r.change(ctx, "(SELECT group_id FROM chores WHERE id = $1)", area, uuid.Nil, func(c *Cleaning) ([]trip.Statement, error) {
		if c.Plan == nil {
			return nil, ErrNoPlan
		}
		if err := c.asked(ctx, by); err != nil {
			return nil, err
		}
		i := slices.IndexFunc(c.areas, func(a cleaningArea) bool { return a.id == area })
		if i < 0 || c.areas[i].status != "pending" {
			return nil, ErrNothingToSwap
		}
		if slices.Contains(c.areas[i].holders, to) {
			return nil, nil
		}
		return c.swapping(by, uuid.New(), c.on, c.areas[i].holders[0], to)
	})
}

func (c *Cleaning) running(ctx context.Context, by, planID uuid.UUID) error {
	if c.GroupID == uuid.Nil || c.Plan == nil {
		return ErrNoPlan
	}
	if err := c.asked(ctx, by); err != nil {
		return err
	}
	if c.stopped || c.Plan.ID != planID {
		return ErrNoPlan
	}
	return nil
}

func (c *Cleaning) swapping(by, id uuid.UUID, on time.Time, a, b uuid.UUID) ([]trip.Statement, error) {
	if a == b || !c.Household.Has(a) || !c.Household.Has(b) {
		return nil, ErrNothingToSwap
	}
	var writes []trip.Statement
	switch {
	case on.Equal(c.on):
		if writes = c.changePlaces(by, a, b, true); len(writes) == 0 {
			return nil, ErrNothingToSwap
		}
	case on.Before(c.swaps) || int(on.Sub(c.swaps).Hours())/24%(7*c.Plan.EveryWeeks) != 0:
		return nil, ErrWeekOver
	}
	other, kind := b, models.HouseholdChangeCleaningSwapped
	switch by {
	case b:
		other = a
	case a:
	default:
		return append(writes, saveSwap(c.Plan.ID, id, on, a, b, by), planChanged(c.GroupID, by)), nil
	}
	return append(writes, saveSwap(c.Plan.ID, id, on, a, b, by), householdChanged(models.HouseholdChange{
		GroupID: c.GroupID, Kind: kind, ActorID: by, TargetUserID: &other, DueOn: &on,
	})), nil
}

func saveSwap(planID, id uuid.UUID, on time.Time, a, b, by uuid.UUID) trip.Statement {
	return trip.Statement{SQL: `
		INSERT INTO cleaning_swaps (id, plan_id, week_on, a, b, created_by) VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (id) DO NOTHING`, Args: []any{id, planID, on, a, b, by}}
}

// changePlaces swaps two people on what is still to do this week. given: by
// said so; else that is taken back.
func (c *Cleaning) changePlaces(by, a, b uuid.UUID, given bool) (writes []trip.Statement) {
	for i := range c.areas {
		area := &c.areas[i]
		if area.status != "pending" || !slices.Contains(area.holders, a) && !slices.Contains(area.holders, b) {
			continue
		}
		was := area.holders
		now := choreschedule.Swapped([][]uuid.UUID{was}, []choreschedule.Swap{{A: a, B: b}})[0]
		if slices.Contains(was, a) && slices.Contains(was, b) {
			continue
		}
		area.holders, area.byHand = now, given
		if !given {
			writes = append(writes, holding(area, nil, nil))
			continue
		}
		from, reason := a, models.HandedGiven
		if slices.Contains(now, a) {
			from = b
		}
		if slices.Contains(now, by) {
			reason = models.HandedTaken
		}
		writes = append(writes, holding(area, &from, &reason))
	}
	return writes
}

// UndoSwap takes a swap back; one that is not there is gone already.
func (r *ChoreRepository) UndoSwap(ctx context.Context, by, planID, id uuid.UUID) (uuid.UUID, error) {
	return r.changeOf(ctx, planID, func(c *Cleaning) ([]trip.Statement, error) {
		if err := c.running(ctx, by, planID); err != nil {
			return nil, err
		}
		i := slices.IndexFunc(c.Plan.Swaps, func(s models.CleaningSwap) bool { return s.ID == id })
		if i < 0 {
			return nil, nil
		}
		s := c.Plan.Swaps[i]
		var writes []trip.Statement
		if s.WeekOn == c.Plan.WeekOn {
			writes = c.changePlaces(by, s.A, s.B, false)
		}
		return append(writes, trip.Statement{SQL: `DELETE FROM cleaning_swaps WHERE id = $1`, Args: []any{id}},
			planNewsTakenBack(c.GroupID, by, models.HouseholdChangeCleaningSwapped)), nil
	})
}

// AreaTurn is the turn at an area that somebody meant: the one with id turn,
// or, when a phone reckoned with a week the household did not have, the one of
// the week that at lies in. pgx.ErrNoRows when there is none.
func (r *ChoreRepository) AreaTurn(ctx context.Context, area uuid.UUID, turn *uuid.UUID, at time.Time) (*models.ChoreAssignment, error) {
	var a models.ChoreAssignment
	err := r.pool.QueryRow(ctx, `
		SELECT a.id, a.chore_id, a.user_id, a.shared_with, a.status, a.due_date, a.assigned_at, a.completed_at, a.skip_reason, a.week_on::text
		FROM chore_assignments a JOIN chores c ON c.id = a.chore_id
		WHERE a.chore_id = $1 AND a.week_on IS NOT NULL
			AND (a.id = $2 OR a.week_on <= ($3::timestamptz AT TIME ZONE `+householdtime.SQL("c.group_id")+`)::date)
		ORDER BY a.id IS NOT DISTINCT FROM $2::uuid DESC, a.week_on DESC LIMIT 1`, area, turn, at).
		Scan(&a.ID, &a.ChoreID, &a.UserID, &a.SharedWith, &a.Status, &a.DueDate, &a.AssignedAt, &a.CompletedAt, &a.SkipReason, &a.WeekOn)
	if err != nil {
		return nil, fmt.Errorf("turn at area: %w", err)
	}
	return &a, nil
}

// TickLate ticks a part, or unticks it, in a turn whose week is over.
func (r *ChoreRepository) TickLate(ctx context.Context, turn, part uuid.UUID, on bool) error {
	return trip.Save(ctx, r.pool, trip.Some(ErrTurnMovedOn, `
		UPDATE chore_assignments SET ticks = CASE WHEN $3
			THEN array_append(array_remove(COALESCE(ticks, '{}'), $2), $2) ELSE array_remove(ticks, $2) END
		WHERE id = $1 AND status = 'skipped'`, turn, part, on))
}

// CompleteLate records that a turn nobody ended in time was done all the same.
func (r *ChoreRepository) CompleteLate(ctx context.Context, turn uuid.UUID, done *models.ChoreCompletion) error {
	return trip.Save(ctx, r.pool, trip.Statement{SQL: lockTurnsBeside, Args: []any{turn}},
		trip.Some(ErrTurnMovedOn, `
			UPDATE chore_assignments SET status = 'completed', completed_at = $2, skip_reason = NULL
			WHERE id = $1 AND status = 'skipped' AND skip_reason = $3`, turn, done.CompletedAt, SkippedPassed),
		insertingCompletion(done))
}

// OpenTurnOf is an open turn whose day is over, with its chore.
type OpenTurnOf struct {
	Turn, Chore, Group uuid.UUID
	Name               string
}

// ListPassedTurns are the open turns, handed out by the week or month, whose
// day ended in the last days; in the zone of each household.
func (r *ChoreRepository) ListPassedTurns(ctx context.Context) ([]OpenTurnOf, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT a.id, c.id, c.group_id, c.name
		FROM chore_assignments a JOIN chores c ON c.id = a.chore_id
		WHERE a.status = 'pending' AND a.due_date < now() AND a.due_date > now() - INTERVAL '3 days'
			AND c.is_active AND c.plan_id IS NULL AND c.frequency IN ('weekly', 'monthly')
			AND (a.due_date AT TIME ZONE `+householdtime.SQL("c.group_id")+`)::date < (now() AT TIME ZONE `+householdtime.SQL("c.group_id")+`)::date`)
	if err != nil {
		return nil, fmt.Errorf("list turns whose day is over: %w", err)
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[OpenTurnOf])
}

// NeedsTurnOver reports whether the household's plan has a week that is over,
// or an area with somebody who has left (TurnOver).
func (r *ChoreRepository) NeedsTurnOver(ctx context.Context, groupID uuid.UUID) (due bool, err error) {
	err = r.pool.QueryRow(ctx, `SELECT EXISTS (`+plansToTurn+` AND p.group_id = $1)`, groupID).Scan(&due)
	return due, err
}

var plansToTurn = `
	SELECT p.group_id FROM cleaning_plans p
	WHERE p.stopped_at IS NULL AND (
		p.swaps_on <= (now() AT TIME ZONE ` + householdtime.SQL("p.group_id") + `)::date
		OR EXISTS (
			SELECT 1 FROM chores c JOIN chore_assignments a ON a.chore_id = c.id AND a.week_on = p.week_on AND a.status = 'pending'
			WHERE c.plan_id = p.id AND c.is_active AND NOT EXISTS (
				SELECT 1 FROM group_memberships gm WHERE gm.group_id = p.group_id AND gm.user_id = a.user_id AND gm.left_at IS NULL)))
		AND EXISTS (SELECT 1 FROM group_memberships gm WHERE gm.group_id = p.group_id AND gm.left_at IS NULL)`

// HouseholdsToTurn are the households with a plan whose week is over, or an
// area with somebody who has left.
func (r *ChoreRepository) HouseholdsToTurn(ctx context.Context) ([]uuid.UUID, error) {
	rows, err := r.pool.Query(ctx, plansToTurn)
	if err != nil {
		return nil, fmt.Errorf("households whose week is over: %w", err)
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}
