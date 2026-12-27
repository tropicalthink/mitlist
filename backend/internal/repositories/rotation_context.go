package repositories

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/householdtime"
)

// LoadRotationContext reads what a fair pick in a household needs (see
// choreschedule.PickAssignee) into a ledger for the fairness window ending
// on [today] (a time in the household's zone).
func LoadRotationContext(ctx context.Context, db DBTX, groupID uuid.UUID, today time.Time) (*choreschedule.Ledger, error) {
	h, err := readRotation(ctx, db, "$1", groupID)
	if err != nil {
		return nil, err
	}
	return h.Ledger(today), nil
}

// RotationOf reads what fair picks in a household are made from.
func (r *ChoreRepository) RotationOf(ctx context.Context, groupID uuid.UUID) (*choreschedule.Household, error) {
	return readRotation(ctx, r.pool, "$1", groupID)
}

// RotationOfChore is RotationOf the chore's household, for a reader that does
// not know it yet; empty when there is no such chore.
func (r *ChoreRepository) RotationOfChore(ctx context.Context, choreID uuid.UUID) (*choreschedule.Household, error) {
	return readRotation(ctx, r.pool, "(SELECT group_id FROM chores WHERE id = $1)", choreID)
}

// readRotation reads the household that group, an SQL expression over id ($1),
// names: its current members, when they joined and their time away (all of it
// not over before the window, so a turn due later can see who is away then; a
// temporary member is away from the day after their last one, D-62), the turns
// each holds open, and the effort points each did per household day. An area
// of the cleaning plan counts for neither: the plan is fair by itself.
func readRotation(ctx context.Context, db DBTX, group string, id uuid.UUID) (*choreschedule.Household, error) {
	h := &choreschedule.Household{Members: map[uuid.UUID]choreschedule.Presence{}}
	since := time.Now().UTC().AddDate(0, 0, -choreschedule.ReadBack)

	zone := func(ctx context.Context) error {
		err := db.QueryRow(ctx, `SELECT `+householdtime.SQL("g.id")+` FROM groups g WHERE g.id = `+group, id).Scan(&h.Zone)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return fmt.Errorf("household time zone: %w", err)
		}
		return nil
	}
	members := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT user_id, joined_at, leaves_on FROM group_memberships
			WHERE group_id = `+group+` AND left_at IS NULL
		`, id)
		if err != nil {
			return fmt.Errorf("query members: %w", err)
		}
		var userID uuid.UUID
		var joined time.Time
		var leavesOn *time.Time
		_, err = pgx.ForEachRow(rows, []any{&userID, &joined, &leavesOn}, func() error {
			p := choreschedule.Presence{Joined: joined}
			if leavesOn != nil {
				p.Away = append(p.Away, choreschedule.AfterDay(*leavesOn))
			}
			h.Members[userID] = p
			return nil
		})
		if err != nil {
			return fmt.Errorf("member rows: %w", err)
		}
		return nil
	}
	away := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT user_id, starts_on, ends_on
			FROM member_away
			WHERE group_id = `+group+` AND ends_on >= $2::date
		`, id, since.Format(time.DateOnly))
		if err != nil {
			return fmt.Errorf("query member away: %w", err)
		}
		var a choreschedule.Holiday
		_, err = pgx.ForEachRow(rows, []any{&a.Of, &a.Days.Start, &a.Days.End}, func() error {
			h.Away = append(h.Away, a)
			return nil
		})
		if err != nil {
			return fmt.Errorf("member away rows: %w", err)
		}
		return nil
	}
	open := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT ca.chore_id, ca.user_id,
				(COALESCE(ca.due_date, NOW()) AT TIME ZONE `+householdtime.SQL(group)+`)::date,
				COALESCE(c.effort, $2)::INTEGER
			FROM chore_assignments ca
			INNER JOIN chores c ON c.id = ca.chore_id
			WHERE c.group_id = `+group+` AND c.is_active AND c.plan_id IS NULL AND ca.status = 'pending'
		`, id, choreschedule.DefaultEffort)
		if err != nil {
			return fmt.Errorf("query open turns: %w", err)
		}
		var o choreschedule.OpenTurn
		_, err = pgx.ForEachRow(rows, []any{&o.Chore, &o.By, &o.Due, &o.Points}, func() error {
			h.Open = append(h.Open, o)
			return nil
		})
		if err != nil {
			return fmt.Errorf("open turn rows: %w", err)
		}
		return nil
	}
	done := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT cc.completed_by,
				(cc.completed_at AT TIME ZONE `+householdtime.SQL(group)+`)::date,
				SUM(COALESCE((
					SELECT CASE WHEN c.plan_id IS NULL THEN c.effort ELSE 0 END FROM chore_assignments ca
					INNER JOIN chores c ON c.id = ca.chore_id
					WHERE ca.id = cc.assignment_id
				), $3))::INTEGER
			FROM chore_completions cc
			WHERE cc.group_id = `+group+` AND cc.completed_at >= $2
			GROUP BY 1, 2
		`, id, since, choreschedule.DefaultEffort)
		if err != nil {
			return fmt.Errorf("query points: %w", err)
		}
		var d choreschedule.Done
		_, err = pgx.ForEachRow(rows, []any{&d.By, &d.Day, &d.Points}, func() error {
			h.Done = append(h.Done, d)
			return nil
		})
		if err != nil {
			return fmt.Errorf("points rows: %w", err)
		}
		return nil
	}
	if err := atOnce(ctx, db, zone, members, away, open, done); err != nil {
		return nil, err
	}
	return h, nil
}
