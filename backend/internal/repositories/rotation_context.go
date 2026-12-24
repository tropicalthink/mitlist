package repositories

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/choreschedule"

	"github.com/mitlist-app/mitlist/internal/householdtime"
)

// LoadRotationContext reads what a fair pick in a household needs (see
// choreschedule.PickAssignee) into a ledger for the fairness window ending
// on [today] (a time in the household's zone): its current members, when
// they joined and their time away (all of it not over before the window, so
// a turn due later can see who is away then; a temporary member is away
// from the day after their last one, D-62), the turns each holds open, and
// the effort points each did per household day.
func LoadRotationContext(ctx context.Context, db DBTX, groupID uuid.UUID, today time.Time) (*choreschedule.Ledger, error) {
	ledger := choreschedule.NewLedger(today)
	first := ledger.First
	windowStart := householdtime.Date(first.Year(), first.Month(), first.Day(), 0, 0, 0, 0, today.Location())

	type holiday struct {
		of   uuid.UUID
		days choreschedule.DateRange
	}
	var holidays []holiday
	members := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT user_id, joined_at, leaves_on FROM group_memberships
			WHERE group_id = $1 AND left_at IS NULL
		`, groupID)
		if err != nil {
			return fmt.Errorf("query members: %w", err)
		}
		defer rows.Close()
		for rows.Next() {
			var userID uuid.UUID
			var joined time.Time
			var leavesOn *time.Time
			if err := rows.Scan(&userID, &joined, &leavesOn); err != nil {
				return fmt.Errorf("scan member: %w", err)
			}
			p := choreschedule.Presence{Joined: joined.In(today.Location())}
			if leavesOn != nil {
				gone := leavesOn.AddDate(0, 0, 1)
				p.Away = append(p.Away, choreschedule.DateRange{Start: gone, End: gone.AddDate(100, 0, 0)})
			}
			ledger.Members[userID] = p
		}
		if err := rows.Err(); err != nil {
			return fmt.Errorf("member rows: %w", err)
		}
		return nil
	}
	away := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT user_id, starts_on, ends_on
			FROM member_away
			WHERE group_id = $1 AND ends_on >= $2::date
		`, groupID, first.Format(time.DateOnly))
		if err != nil {
			return fmt.Errorf("query member away: %w", err)
		}
		defer rows.Close()
		for rows.Next() {
			var h holiday
			if err := rows.Scan(&h.of, &h.days.Start, &h.days.End); err != nil {
				return fmt.Errorf("scan member away: %w", err)
			}
			holidays = append(holidays, h)
		}
		if err := rows.Err(); err != nil {
			return fmt.Errorf("member away rows: %w", err)
		}
		return nil
	}
	open := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT ca.chore_id, ca.user_id,
				(COALESCE(ca.due_date, NOW()) AT TIME ZONE household_time_zone(c.group_id))::date,
				COALESCE(c.effort, $2)::INTEGER
			FROM chore_assignments ca
			INNER JOIN chores c ON c.id = ca.chore_id
			WHERE c.group_id = $1 AND c.is_active AND ca.status = 'pending'
		`, groupID, choreschedule.DefaultEffort)
		if err != nil {
			return fmt.Errorf("query open turns: %w", err)
		}
		defer rows.Close()
		for rows.Next() {
			var o choreschedule.OpenTurn
			if err := rows.Scan(&o.Chore, &o.By, &o.Due, &o.Points); err != nil {
				return fmt.Errorf("scan open turn: %w", err)
			}
			ledger.Open = append(ledger.Open, o)
		}
		if err := rows.Err(); err != nil {
			return fmt.Errorf("open turn rows: %w", err)
		}
		return nil
	}
	done := func(ctx context.Context) error {
		rows, err := db.Query(ctx, `
			SELECT cc.completed_by,
				(cc.completed_at AT TIME ZONE household_time_zone(c.group_id))::date,
				SUM(COALESCE(c.effort, $3))::INTEGER
			FROM chore_completions cc
			INNER JOIN chore_assignments ca ON ca.id = cc.assignment_id
			INNER JOIN chores c ON c.id = ca.chore_id
			WHERE c.group_id = $1 AND cc.completed_at >= $2
			GROUP BY 1, 2
		`, groupID, windowStart, choreschedule.DefaultEffort)
		if err != nil {
			return fmt.Errorf("query points: %w", err)
		}
		defer rows.Close()
		for rows.Next() {
			var d choreschedule.Done
			if err := rows.Scan(&d.By, &d.Day, &d.Points); err != nil {
				return fmt.Errorf("scan points: %w", err)
			}
			ledger.Done = append(ledger.Done, d)
		}
		return rows.Err()
	}
	if err := atOnce(ctx, db, members, away, open, done); err != nil {
		return nil, err
	}
	for _, h := range holidays {
		if p, ok := ledger.Members[h.of]; ok {
			p.Away = append(p.Away, h.days)
			ledger.Members[h.of] = p
		}
	}
	return ledger, nil
}
