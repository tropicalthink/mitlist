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
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ChoreRepository handles chore persistence.
type ChoreRepository struct {
	pool DBTX
}

// NewChoreRepository creates a new ChoreRepository.
func NewChoreRepository(pool DBTX) *ChoreRepository {
	return &ChoreRepository{pool: pool}
}

// CreateChore inserts a new chore.
func (r *ChoreRepository) CreateChore(ctx context.Context, chore *models.Chore) error {
	return insertingChore(chore).Run(ctx, r.pool)
}

// SaveNewChore inserts a chore with its rotation and, unless nil, its first
// turn, all or none: a chore saved without its rotation could never be ticked
// off.
func (r *ChoreRepository) SaveNewChore(ctx context.Context, chore *models.Chore, state *models.ChoreRotationState, first *models.ChoreAssignment) error {
	insert := insertingChore(chore)
	state.ChoreID = chore.ID
	statements := []trip.Statement{
		// Held, nobody becomes someone else (D-83) until this is saved.
		{SQL: `SELECT 1 FROM groups WHERE id = $1 FOR KEY SHARE`, Args: []any{chore.GroupID}},
		insert, insertingRotation(state),
	}
	if len(state.MemberOrder) > 0 {
		statements = append(statements, trip.Statement{
			SQL:  `UPDATE chore_rotation_states SET member_order = ` + byTheirNamesNow("$2", "$3") + ` WHERE chore_id = $1`,
			Args: []any{chore.ID, state.MemberOrder, chore.GroupID},
		})
	}
	if first == nil {
		return trip.Save(ctx, r.pool, statements...)
	}
	first.ChoreID = chore.ID
	return r.saveTurns(ctx, chore.ID, &first.UserID, append(statements, insertingTurn(first))...)
}

func insertingChore(chore *models.Chore) trip.Statement {
	if chore.ID == uuid.Nil {
		chore.ID = uuid.New()
	}
	periodConfig := chore.PeriodConfig
	if periodConfig == nil {
		periodConfig = []string{}
	}
	if chore.AssignmentConfig == nil {
		chore.AssignmentConfig = []uuid.UUID{}
	}
	query := `
		INSERT INTO chores (
			id, group_id, name, description, rotation_type, frequency,
			period_interval, period_config, start_date, track_date_only, rollover,
			assignment_type, assignment_config, is_active, supplies, category, effort, created_at, updated_at
		)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, ` + byTheirNamesNow("$13", "$2") + `, $14, $15, $16, $17, NOW(), NOW())
		RETURNING created_at, updated_at, assignment_config
	`
	return trip.Statement{
		SQL: query,
		Args: []any{
			chore.ID, chore.GroupID, chore.Name, chore.Description,
			chore.RotationType, chore.Frequency, chore.PeriodInterval, periodConfig,
			chore.StartDate, chore.TrackDateOnly, chore.Rollover, chore.AssignmentType,
			chore.AssignmentConfig, chore.IsActive, chore.Supplies, chore.Category, chore.Effort,
		},
		Scan: func(row pgx.Row) error { return row.Scan(&chore.CreatedAt, &chore.UpdatedAt, &chore.AssignmentConfig) },
	}
}

// choreColumns are a chore's (c), in choreFields' order.
const choreColumns = `c.id, c.group_id, c.name, c.description, c.rotation_type, c.frequency,
	c.period_interval, c.period_config, c.start_date, c.track_date_only, c.rollover,
	c.assignment_type, c.assignment_config, c.is_active, c.supplies, c.category, c.effort, c.created_at, c.updated_at,
	c.plan_id, CASE WHEN NOT c.is_active THEN c.rests_in END`

func choreFields(c *models.Chore) []any {
	return []any{
		&c.ID, &c.GroupID, &c.Name, &c.Description,
		&c.RotationType, &c.Frequency, &c.PeriodInterval, &c.PeriodConfig,
		&c.StartDate, &c.TrackDateOnly, &c.Rollover, &c.AssignmentType,
		&c.AssignmentConfig, &c.IsActive, &c.Supplies, &c.Category, &c.Effort,
		&c.CreatedAt, &c.UpdatedAt, &c.PlanID, &c.RestsIn,
	}
}

// notGone leaves out the chores (c) that a household had as areas of a
// cleaning plan and has no more: they are kept only to be brought back.
const notGone = `(c.plan_id IS NULL OR c.is_active)`

// GetChoreByID retrieves a chore by ID.
func (r *ChoreRepository) GetChoreByID(ctx context.Context, id uuid.UUID) (*models.Chore, error) {
	return r.choreOf(ctx, "$1", id)
}

// GetChoreOfSubtask is GetChoreByID for a reader that knows only the subtask.
func (r *ChoreRepository) GetChoreOfSubtask(ctx context.Context, subtaskID uuid.UUID) (*models.Chore, error) {
	return r.choreOf(ctx, "(SELECT chore_id FROM chore_subtasks WHERE id = $1)", subtaskID)
}

func (r *ChoreRepository) choreOf(ctx context.Context, chore string, id uuid.UUID) (*models.Chore, error) {
	var c models.Chore
	err := r.pool.QueryRow(ctx, `SELECT `+choreColumns+` FROM chores c WHERE c.id = `+chore, id).Scan(choreFields(&c)...)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("chore not found: %w", err)
		}
		return nil, fmt.Errorf("failed to get chore: %w", err)
	}
	return &c, nil
}

// ListChoresByGroup retrieves chores for a group with pagination.
func (r *ChoreRepository) ListChoresByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.Chore, error) {
	query := `
		SELECT ` + choreColumns + `
		FROM chores c
		WHERE c.group_id = $1 AND ` + notGone + `
		ORDER BY c.created_at DESC, c.id DESC
		LIMIT $2 OFFSET $3
	`
	limit = clampLimit(limit)
	rows, err := r.pool.Query(ctx, query, groupID, limit, offset)
	if err != nil {
		return nil, fmt.Errorf("failed to list chores: %w", err)
	}
	defer rows.Close()

	var chores []models.Chore
	for rows.Next() {
		var c models.Chore
		if err := rows.Scan(choreFields(&c)...); err != nil {
			return nil, fmt.Errorf("failed to scan chore: %w", err)
		}
		chores = append(chores, c)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("chore rows error: %w", err)
	}
	return chores, nil
}

// ListCurrentChoresByGroup returns chores with their latest pending and last
// finished assignment, and the household's time zone, which places their due
// dates (one round trip for both).
func (r *ChoreRepository) ListCurrentChoresByGroup(ctx context.Context, groupID uuid.UUID, limit, offset int) ([]models.CurrentChore, string, error) {
	// The page is chosen by the pending turn's due date; each chore's latest
	// finished turn is looked up only for the chores on that page.
	query := `
		SELECT
			p.id, p.group_id, p.name, p.description, p.rotation_type, p.frequency,
			p.period_interval, p.period_config, p.start_date, p.track_date_only, p.rollover,
			p.assignment_type, p.assignment_config, p.is_active, p.supplies, p.category, p.effort, p.created_at, p.updated_at,
			p.plan_id, p.rests_in,
			p.pa_id, p.pa_chore_id, p.pa_user_id, p.pa_status, p.pa_due_date, p.pa_assigned_at, p.pa_completed_at, p.pa_skip_reason,
			p.pa_handed_from, p.pa_handed_reason, p.pa_week_on::text, p.pa_shared_with,
			(SELECT ma.ends_on::text FROM member_away ma
			 WHERE p.pa_handed_reason = 'away' AND ma.group_id = $1 AND ma.user_id = p.pa_handed_from
			   AND (p.pa_due_date AT TIME ZONE ` + householdtime.SQL("$1") + `)::date BETWEEN ma.starts_on AND ma.ends_on
			 ORDER BY ma.ends_on DESC LIMIT 1),
			la.id, la.chore_id, la.user_id, la.status, la.due_date, la.assigned_at, la.completed_at, la.skip_reason,
			la.completed_by, la.week_on::text, la.shared_with,
			` + householdtime.SQL("$1") + `
		FROM (
			SELECT
				c.id, c.group_id, c.name, c.description, c.rotation_type, c.frequency,
				c.period_interval, c.period_config, c.start_date, c.track_date_only, c.rollover,
				c.assignment_type, c.assignment_config, c.is_active, c.supplies, c.category, c.effort, c.created_at, c.updated_at,
				c.plan_id, CASE WHEN NOT c.is_active THEN c.rests_in END AS rests_in,
				pa.id AS pa_id, pa.chore_id AS pa_chore_id, pa.user_id AS pa_user_id, pa.status AS pa_status,
				pa.due_date AS pa_due_date, pa.assigned_at AS pa_assigned_at, pa.completed_at AS pa_completed_at,
				pa.skip_reason AS pa_skip_reason, pa.handed_from AS pa_handed_from, pa.handed_reason AS pa_handed_reason,
				pa.week_on AS pa_week_on, pa.shared_with AS pa_shared_with
			FROM chores c
			LEFT JOIN LATERAL (
				SELECT id, chore_id, user_id, status, due_date, assigned_at, completed_at, skip_reason, handed_from, handed_reason, week_on, shared_with
				FROM chore_assignments
				WHERE chore_id = c.id AND status = 'pending'
				ORDER BY assigned_at DESC, id DESC
				LIMIT 1
			) pa ON true
			WHERE c.group_id = $1 AND ` + notGone + `
			ORDER BY pa.due_date ASC NULLS LAST, c.name ASC, c.id ASC
			LIMIT $2 OFFSET $3
		) p
		LEFT JOIN LATERAL (
			SELECT id, chore_id, user_id, status, due_date, assigned_at, completed_at, skip_reason, week_on, shared_with,
				(SELECT cc.completed_by FROM chore_completions cc
				 WHERE cc.assignment_id = chore_assignments.id
				 ORDER BY cc.completed_at DESC LIMIT 1) AS completed_by
			FROM chore_assignments
			WHERE chore_id = p.id AND status <> 'pending'
			ORDER BY completed_at DESC NULLS LAST, assigned_at DESC, id DESC
			LIMIT 1
		) la ON true
		ORDER BY p.pa_due_date ASC NULLS LAST, p.name ASC, p.id ASC
	`
	limit = clampLimit(limit)
	rows, err := r.pool.Query(ctx, query, groupID, limit, offset)
	if err != nil {
		return nil, "", fmt.Errorf("failed to list current chores: %w", err)
	}
	defer rows.Close()

	var current []models.CurrentChore
	var zone string
	for rows.Next() {
		var item models.CurrentChore
		var pending nullableAssignment
		var last nullableAssignment
		if err := rows.Scan(
			&item.Chore.ID, &item.Chore.GroupID, &item.Chore.Name, &item.Chore.Description,
			&item.Chore.RotationType, &item.Chore.Frequency, &item.Chore.PeriodInterval,
			&item.Chore.PeriodConfig, &item.Chore.StartDate, &item.Chore.TrackDateOnly,
			&item.Chore.Rollover, &item.Chore.AssignmentType, &item.Chore.AssignmentConfig,
			&item.Chore.IsActive, &item.Chore.Supplies, &item.Chore.Category, &item.Chore.Effort,
			&item.Chore.CreatedAt, &item.Chore.UpdatedAt, &item.Chore.PlanID, &item.Chore.RestsIn,
			&pending.ID, &pending.ChoreID, &pending.UserID, &pending.Status, &pending.DueDate, &pending.AssignedAt, &pending.CompletedAt, &pending.SkipReason,
			&pending.HandedFrom, &pending.HandedReason, &pending.WeekOn, &pending.SharedWith, &pending.AwayEndsOn,
			&last.ID, &last.ChoreID, &last.UserID, &last.Status, &last.DueDate, &last.AssignedAt, &last.CompletedAt, &last.SkipReason,
			&last.CompletedBy, &last.WeekOn, &last.SharedWith,
			&zone,
		); err != nil {
			return nil, "", fmt.Errorf("failed to scan current chore: %w", err)
		}
		item.PendingAssignment = pending.assignment()
		item.LastAssignment = last.assignment()
		current = append(current, item)
	}
	if err := rows.Err(); err != nil {
		return nil, "", fmt.Errorf("current chore rows error: %w", err)
	}
	return current, zone, nil
}

// ListMemberAway returns the household's holidays that end on or after
// [from], for its current members, soonest first.
func (r *ChoreRepository) ListMemberAway(ctx context.Context, groupID uuid.UUID, from time.Time) ([]models.MemberAway, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT ma.user_id, ma.starts_on::text, ma.ends_on::text
		FROM member_away ma
		INNER JOIN group_memberships gm
			ON gm.group_id = ma.group_id AND gm.user_id = ma.user_id AND gm.left_at IS NULL
		WHERE ma.group_id = $1 AND ma.ends_on >= $2::date
		ORDER BY ma.starts_on, ma.user_id
	`, groupID, from.Format(time.DateOnly))
	if err != nil {
		return nil, fmt.Errorf("failed to list member away: %w", err)
	}
	defer rows.Close()
	away := []models.MemberAway{}
	for rows.Next() {
		var a models.MemberAway
		if err := rows.Scan(&a.UserID, &a.StartsOn, &a.EndsOn); err != nil {
			return nil, fmt.Errorf("failed to scan member away: %w", err)
		}
		away = append(away, a)
	}
	return away, rows.Err()
}

// ListAbsences returns when the household's current members are not there
// from the day [from] on, as a pick sees it (LoadRotationContext): their time
// away, and for a temporary member every day after their last one. Empty when
// everyone is there.
func (r *ChoreRepository) ListAbsences(ctx context.Context, groupID uuid.UUID, from time.Time) (map[uuid.UUID][]choreschedule.DateRange, error) {
	return r.absences(ctx, "$1", groupID, from)
}

// WhereaboutsOfChore answers the time zone of the chore's household and its
// ListAbsences, for a reader that does not know the household yet; nothing
// when there is no such chore.
func (r *ChoreRepository) WhereaboutsOfChore(ctx context.Context, choreID uuid.UUID, from time.Time) (zone string, absences map[uuid.UUID][]choreschedule.DateRange, err error) {
	const its = "(SELECT group_id FROM chores WHERE id = $1)"
	err = atOnce(ctx, r.pool, func(ctx context.Context) error {
		if err := r.pool.QueryRow(ctx, "SELECT "+householdtime.SQL(its), choreID).Scan(&zone); err != nil {
			return fmt.Errorf("household time zone: %w", err)
		}
		return nil
	}, func(ctx context.Context) (err error) {
		absences, err = r.absences(ctx, its, choreID, from)
		return err
	})
	return zone, absences, err
}

// absences is ListAbsences of the household that group, an SQL expression
// over id ($1), names.
func (r *ChoreRepository) absences(ctx context.Context, group string, id uuid.UUID, from time.Time) (map[uuid.UUID][]choreschedule.DateRange, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT ma.user_id, ma.starts_on, ma.ends_on
		FROM member_away ma
		INNER JOIN group_memberships gm
			ON gm.group_id = ma.group_id AND gm.user_id = ma.user_id AND gm.left_at IS NULL
		WHERE ma.group_id = `+group+` AND ma.ends_on >= $2::date
		UNION ALL
		SELECT user_id, leaves_on + 1, (leaves_on + INTERVAL '100 years')::date
		FROM group_memberships
		WHERE group_id = `+group+` AND left_at IS NULL AND leaves_on IS NOT NULL
	`, id, from.Format(time.DateOnly))
	if err != nil {
		return nil, fmt.Errorf("failed to list absences: %w", err)
	}
	defer rows.Close()
	absences := map[uuid.UUID][]choreschedule.DateRange{}
	for rows.Next() {
		var userID uuid.UUID
		var r choreschedule.DateRange
		if err := rows.Scan(&userID, &r.Start, &r.End); err != nil {
			return nil, fmt.Errorf("failed to scan absence: %w", err)
		}
		absences[userID] = append(absences[userID], r)
	}
	return absences, rows.Err()
}

// ListEndedAwayOf returns [userID]'s time away in the household that ended
// between [from] and the day before [today], each with the turns passed on
// from them during it (plans/072, thread 6: "Your turns are yours again.").
// Only time away that passed something on.
func (r *ChoreRepository) ListEndedAwayOf(ctx context.Context, groupID, userID uuid.UUID, from, today time.Time) ([]models.MemberAway, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT ma.user_id, ma.starts_on::text, ma.ends_on::text, h.handed
		FROM member_away ma
		CROSS JOIN LATERAL (
			SELECT count(*)::int AS handed
			FROM chore_assignments ca
			INNER JOIN chores c ON c.id = ca.chore_id
			WHERE c.group_id = ma.group_id AND ca.handed_from = ma.user_id
			  AND ca.handed_reason = 'away'
			  AND (ca.due_date AT TIME ZONE `+householdtime.SQL("ma.group_id")+`)::date
			      BETWEEN ma.starts_on AND ma.ends_on
		) h
		WHERE ma.group_id = $1 AND ma.user_id = $2
		  AND ma.ends_on >= $3::date AND ma.ends_on < $4::date AND h.handed > 0
		ORDER BY ma.ends_on DESC
	`, groupID, userID, from.Format(time.DateOnly), today.Format(time.DateOnly))
	if err != nil {
		return nil, fmt.Errorf("failed to list ended time away: %w", err)
	}
	defer rows.Close()
	away := []models.MemberAway{}
	for rows.Next() {
		var a models.MemberAway
		if err := rows.Scan(&a.UserID, &a.StartsOn, &a.EndsOn, &a.Handed); err != nil {
			return nil, fmt.Errorf("failed to scan ended time away: %w", err)
		}
		away = append(away, a)
	}
	return away, rows.Err()
}

// SetMemberAway records that a member is away on [days], replacing any holiday
// of theirs that had not ended by then (one that began earlier is cut short
// the day before, so past days stay counted), with [news] of it for the
// household's feed, and gives their open turns to whom pick says, all or none.
// Each turn records that it came from them (models.HandedAway). It returns the
// chores whose turn was passed on.
func (r *ChoreRepository) SetMemberAway(ctx context.Context, groupID, userID uuid.UUID, days choreschedule.DateRange, news models.HouseholdChange, pick PickTurns) ([]uuid.UUID, error) {
	// The household first, as leaving takes it, so the two never wait for
	// each other; then the person, so two taps make one holiday.
	locks := []trip.Statement{
		{SQL: `SELECT 1 FROM groups WHERE id = $1 FOR NO KEY UPDATE`, Args: []any{groupID}},
		{SQL: `SELECT 1 FROM group_memberships WHERE group_id = $1 AND user_id = $2 FOR UPDATE`, Args: []any{groupID, userID}},
	}
	var turns turnsOf
	tx, err := hold(ctx, r.pool, locks, func(tx pgx.Tx) []func(context.Context) error {
		return turns.reads(tx, groupID, userID)
	})
	if err != nil {
		return nil, fmt.Errorf("set member away: %w", err)
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op

	turns.household.AwayOn(userID, days)
	passed, give, err := turns.pass(groupID, userID, models.HandedAway, pick)
	if err != nil {
		return nil, err
	}
	start := days.Start.Format(time.DateOnly)
	writes := append(endAwayBefore(groupID, userID, "$3::date", start), trip.Statement{SQL: `
		INSERT INTO member_away (group_id, user_id, starts_on, ends_on)
		VALUES ($1, $2, $3::date, $4::date)
	`, Args: []any{groupID, userID, start, days.End.Format(time.DateOnly)}}, householdChanged(news))
	return passed, trip.Finish(ctx, tx, append(writes, give...)...)
}

// ClearMemberAway ends a member's holiday as of the household's today: they
// are home from today on, and the days already away stay counted.
func (r *ChoreRepository) ClearMemberAway(ctx context.Context, groupID, userID uuid.UUID) error {
	// The person first, as SetMemberAway: said in the same moment, each would
	// hold a day the other is waiting for.
	return trip.Save(ctx, r.pool, append([]trip.Statement{
		{SQL: `SELECT 1 FROM group_memberships WHERE group_id = $1 AND user_id = $2 FOR UPDATE`, Args: []any{groupID, userID}},
	}, endAwayBefore(groupID, userID, "(now() AT TIME ZONE household_time_zone($1))::date")...)...)
}

// endAwayBefore ends someone's time away before day, an SQL expression that
// may use args from $3 on.
func endAwayBefore(groupID, userID uuid.UUID, day string, args ...any) []trip.Statement {
	args = append([]any{groupID, userID}, args...)
	return []trip.Statement{
		{SQL: `
			DELETE FROM member_away
			WHERE group_id = $1 AND user_id = $2 AND starts_on >= ` + day, Args: args},
		{SQL: `
			UPDATE member_away SET ends_on = ` + day + ` - 1
			WHERE group_id = $1 AND user_id = $2 AND ends_on >= ` + day + ` AND starts_on < ` + day, Args: args},
	}
}

// HeldTurn is an open turn of an active chore, with the chore and its
// rotation.
type HeldTurn struct {
	Turn     models.ChoreAssignment
	Chore    models.Chore
	Rotation models.ChoreRotationState
}

// PassedTurn is a turn to give to To; Next is then the rotation's index.
type PassedTurn struct {
	Turn, Chore, To uuid.UUID
	Next            int
}

// PickTurns says which of someone's open turns go to whom in their household,
// or refuses.
type PickTurns func(held []HeldTurn, household *choreschedule.Household) ([]PassedTurn, error)

// turnsOf is what someone's open turns are passed on from.
type turnsOf struct {
	held      []HeldTurn
	household *choreschedule.Household
	cleaning  *Cleaning // the household's areas, given on beside them
}

func (t *turnsOf) reads(tx pgx.Tx, groupID, userID uuid.UUID) []func(context.Context) error {
	return []func(context.Context) error{
		func(ctx context.Context) (err error) {
			t.held, err = heldTurns(ctx, tx, groupID, userID)
			return err
		},
		func(ctx context.Context) (err error) {
			t.household, err = readRotation(ctx, tx, "$1", groupID)
			return err
		},
		func(ctx context.Context) (err error) {
			t.cleaning, err = readCleaning(ctx, tx, itsOwnGroup, groupID, uuid.Nil)
			return err
		},
	}
}

// pass gives the turns to whom pick says and moves the chores' rotations on,
// recording on each that it came from userID and why (models.HandedAway,
// models.HandedLeaving). It answers the chores and what to write.
func (t *turnsOf) pass(groupID, userID uuid.UUID, reason string, pick PickTurns) (chores []uuid.UUID, give []trip.Statement, err error) {
	passed, err := pick(t.held, t.household)
	if err != nil {
		return nil, nil, err
	}
	for _, p := range passed {
		chores = append(chores, p.Chore)
		give = append(give, trip.Statement{SQL: `
			UPDATE chore_assignments SET user_id = $2, reminder_sent_at = NULL, handed_from = $3, handed_reason = $4
			WHERE id = $1
		`, Args: []any{p.Turn, p.To, userID, reason}}, trip.Statement{SQL: `
			UPDATE chore_rotation_states SET current_index = $1 WHERE chore_id = $2
		`, Args: []any{p.Next, p.Chore}})
		if _, here := t.household.Members[p.To]; !here {
			// A rotation still naming someone who has moved out.
			give = append(give, passingOnFormerMembersTurns(groupID)...)
		}
	}
	t.cleaning.Household = t.household
	areas, relieved := t.cleaning.relieving(userID, reason)
	return append(chores, areas...), append(give, relieved...), nil
}

// heldTurns takes userID's open turns in the household's active chores.
func heldTurns(ctx context.Context, tx pgx.Tx, groupID, userID uuid.UUID) ([]HeldTurn, error) {
	rows, err := tx.Query(ctx, `
		SELECT ca.id, ca.chore_id, ca.user_id, ca.status, ca.due_date, ca.assigned_at,
			s.id, s.chore_id, s.member_order, s.current_index, `+choreColumns+`
		FROM chore_assignments ca
		INNER JOIN chores c ON c.id = ca.chore_id
		INNER JOIN chore_rotation_states s ON s.chore_id = c.id
		WHERE c.group_id = $1 AND c.is_active AND ca.user_id = $2 AND ca.status = 'pending'
		ORDER BY ca.due_date, ca.id
		FOR KEY SHARE OF c FOR UPDATE OF ca
	`, groupID, userID)
	if err != nil {
		return nil, fmt.Errorf("failed to list pending turns: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (h HeldTurn, err error) {
		err = row.Scan(append([]any{
			&h.Turn.ID, &h.Turn.ChoreID, &h.Turn.UserID, &h.Turn.Status, &h.Turn.DueDate, &h.Turn.AssignedAt,
			&h.Rotation.ID, &h.Rotation.ChoreID, &h.Rotation.MemberOrder, &h.Rotation.CurrentIndex,
		}, choreFields(&h.Chore)...)...)
		return h, err
	})
}

// GetChoreLoadByGroup returns the number of chore completions per member for a
// group since the given time, ordered by who has done the most.
func (r *ChoreRepository) GetChoreLoadByGroup(ctx context.Context, groupID uuid.UUID, since time.Time) ([]models.ChoreLoadEntry, error) {
	query := `
		SELECT cc.completed_by, COUNT(*)::INTEGER AS completed_count,
			SUM(COALESCE(c.effort, $3))::INTEGER AS points
		FROM chore_completions cc
		INNER JOIN chore_assignments ca ON ca.id = cc.assignment_id
		INNER JOIN chores c ON c.id = ca.chore_id
		WHERE c.group_id = $1 AND cc.completed_at >= $2 AND c.plan_id IS NULL
		GROUP BY cc.completed_by
		ORDER BY points DESC, completed_count DESC, cc.completed_by ASC
	`
	rows, err := r.pool.Query(ctx, query, groupID, since, choreschedule.DefaultEffort)
	if err != nil {
		return nil, fmt.Errorf("failed to get chore load: %w", err)
	}
	defer rows.Close()

	var entries []models.ChoreLoadEntry
	for rows.Next() {
		var e models.ChoreLoadEntry
		if err := rows.Scan(&e.UserID, &e.CompletedCount, &e.Points); err != nil {
			return nil, fmt.Errorf("failed to scan chore load: %w", err)
		}
		entries = append(entries, e)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("chore load rows error: %w", err)
	}
	return entries, nil
}

// GetChoreStats returns tracked execution count, last execution, and average spacing.
func (r *ChoreRepository) GetChoreStats(ctx context.Context, choreID uuid.UUID) (*models.ChoreStats, error) {
	query := `
		WITH completions AS (
			SELECT cc.completed_at, cc.completed_by
			FROM chore_completions cc
			INNER JOIN chore_assignments ca ON ca.id = cc.assignment_id
			WHERE ca.chore_id = $1
		),
		ordered AS (
			SELECT
				completed_at,
				completed_by,
				LAG(completed_at) OVER (ORDER BY completed_at ASC, completed_by ASC) AS previous_completed_at
			FROM completions
		),
		rollup AS (
			SELECT
				COUNT(*)::INTEGER AS tracked_count,
				MAX(completed_at) AS last_tracked_at,
				AVG(EXTRACT(EPOCH FROM (completed_at - previous_completed_at)) / 3600.0)
					FILTER (WHERE previous_completed_at IS NOT NULL) AS average_frequency_hours
			FROM ordered
		)
		SELECT
			rollup.tracked_count,
			rollup.last_tracked_at,
			(
				SELECT completed_by
				FROM completions
				ORDER BY completed_at DESC, completed_by ASC
				LIMIT 1
			) AS last_done_by_user_id,
			rollup.average_frequency_hours
		FROM rollup
	`
	var stats models.ChoreStats
	err := r.pool.QueryRow(ctx, query, choreID).Scan(
		&stats.TrackedCount,
		&stats.LastTrackedAt,
		&stats.LastDoneByUserID,
		&stats.AverageFrequencyHours,
	)
	if err != nil {
		return nil, fmt.Errorf("failed to get chore stats: %w", err)
	}
	return &stats, nil
}

type nullableAssignment struct {
	ID          *uuid.UUID
	ChoreID     *uuid.UUID
	UserID      *uuid.UUID
	Status      *string
	DueDate     *time.Time
	AssignedAt  *time.Time
	CompletedAt *time.Time
	SkipReason  *string
	CompletedBy *uuid.UUID

	HandedFrom   *uuid.UUID
	HandedReason *string
	AwayEndsOn   *string
	WeekOn       *string
	SharedWith   []uuid.UUID
}

func (a nullableAssignment) assignment() *models.ChoreAssignment {
	if a.ID == nil || a.ChoreID == nil || a.UserID == nil || a.Status == nil || a.AssignedAt == nil {
		return nil
	}
	return &models.ChoreAssignment{
		ID:          *a.ID,
		ChoreID:     *a.ChoreID,
		UserID:      *a.UserID,
		Status:      *a.Status,
		DueDate:     a.DueDate,
		AssignedAt:  *a.AssignedAt,
		CompletedAt: a.CompletedAt,
		SkipReason:  a.SkipReason,
		CompletedBy: a.CompletedBy,

		HandedFrom:   a.HandedFrom,
		HandedReason: a.HandedReason,
		AwayEndsOn:   a.AwayEndsOn,
		WeekOn:       a.WeekOn,
		SharedWith:   a.SharedWith,
	}
}

// byTheirNamesNow is people, an SQL expression for the ids chosen for a
// rotation, with a guest who became a member since (D-83) as that member. In a
// statement after one that holds the household.
func byTheirNamesNow(people, group string) string {
	return `(SELECT COALESCE(array_agg(who ORDER BY nth), '{}') FROM (
		SELECT COALESCE(m.merged_into, chosen.id) AS who, min(chosen.nth) AS nth
		FROM unnest(` + people + `::uuid[]) WITH ORDINALITY AS chosen(id, nth)
		LEFT JOIN group_memberships m ON m.group_id = ` + group + ` AND m.user_id = chosen.id AND m.left_at IS NOT NULL
		GROUP BY 1) AS named)`
}

// UpdateChore updates a chore.
func (r *ChoreRepository) UpdateChore(ctx context.Context, chore *models.Chore) error {
	query := `
		UPDATE chores
		SET name = $1, description = $2, rotation_type = $3, frequency = $4,
			period_interval = $5, period_config = $6, start_date = $7,
			track_date_only = $8, rollover = $9, assignment_type = $10,
			assignment_config = ` + byTheirNamesNow("$11", "chores.group_id") + `, is_active = $12, supplies = $13, category = $14, effort = $15, updated_at = NOW(),
			rests_in = CASE WHEN is_active = $12 THEN rests_in END -- whoever puts it away or takes it up again says so
		WHERE id = $16
		RETURNING updated_at, assignment_config
	`
	err := trip.Save(ctx, r.pool,
		trip.Statement{SQL: `SELECT 1 FROM groups WHERE id = (SELECT group_id FROM chores WHERE id = $1) FOR KEY SHARE`, Args: []any{chore.ID}},
		trip.Statement{SQL: query, Args: []any{
			chore.Name, chore.Description, chore.RotationType,
			chore.Frequency, chore.PeriodInterval, chore.PeriodConfig, chore.StartDate,
			chore.TrackDateOnly, chore.Rollover, chore.AssignmentType,
			chore.AssignmentConfig, chore.IsActive, chore.Supplies, chore.Category, chore.Effort, chore.ID,
		}, Scan: func(row pgx.Row) error { return row.Scan(&chore.UpdatedAt, &chore.AssignmentConfig) }})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return fmt.Errorf("chore not found: %w", err)
		}
		return fmt.Errorf("failed to update chore: %w", err)
	}
	return nil
}

// DeleteChore deletes a chore by ID.
func (r *ChoreRepository) DeleteChore(ctx context.Context, id uuid.UUID) error {
	query := `DELETE FROM chores WHERE id = $1`
	tag, err := r.pool.Exec(ctx, query, id)
	if err != nil {
		return fmt.Errorf("failed to delete chore: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return notFound("chore")
	}
	return nil
}

// CreateRotationState inserts a new rotation state for a chore.
func (r *ChoreRepository) CreateRotationState(ctx context.Context, state *models.ChoreRotationState) error {
	if err := insertingRotation(state).Run(ctx, r.pool); err != nil {
		return fmt.Errorf("failed to create rotation state: %w", err)
	}
	return nil
}

func insertingRotation(state *models.ChoreRotationState) trip.Statement {
	state.ID = uuid.New()
	return trip.Statement{SQL: `
		INSERT INTO chore_rotation_states (id, chore_id, member_order, current_index)
		VALUES ($1, $2, $3, $4)
	`, Args: []any{state.ID, state.ChoreID, state.MemberOrder, state.CurrentIndex}}
}

// GetRotationState retrieves the rotation state for a chore.
func (r *ChoreRepository) GetRotationState(ctx context.Context, choreID uuid.UUID) (*models.ChoreRotationState, error) {
	query := `
		SELECT id, chore_id, member_order, current_index
		FROM chore_rotation_states
		WHERE chore_id = $1
	`
	var s models.ChoreRotationState
	err := r.pool.QueryRow(ctx, query, choreID).Scan(&s.ID, &s.ChoreID, &s.MemberOrder, &s.CurrentIndex)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("rotation state not found: %w", err)
		}
		return nil, fmt.Errorf("failed to get rotation state: %w", err)
	}
	return &s, nil
}

// GetRotationStatesByChoreIDs retrieves rotation states for the supplied chores.
func (r *ChoreRepository) GetRotationStatesByChoreIDs(ctx context.Context, choreIDs []uuid.UUID) ([]models.ChoreRotationState, error) {
	if len(choreIDs) == 0 {
		return nil, nil
	}
	rows, err := r.pool.Query(ctx, `
		SELECT id, chore_id, member_order, current_index
		FROM chore_rotation_states
		WHERE chore_id = ANY($1)
	`, choreIDs)
	if err != nil {
		return nil, fmt.Errorf("failed to get rotation states: %w", err)
	}
	defer rows.Close()

	var states []models.ChoreRotationState
	for rows.Next() {
		var s models.ChoreRotationState
		if err := rows.Scan(&s.ID, &s.ChoreID, &s.MemberOrder, &s.CurrentIndex); err != nil {
			return nil, fmt.Errorf("failed to scan rotation state: %w", err)
		}
		states = append(states, s)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("rotation state rows: %w", err)
	}
	return states, nil
}

// GetRotationStatesByGroup retrieves the rotation states of a household's
// chores.
func (r *ChoreRepository) GetRotationStatesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ChoreRotationState, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT s.id, s.chore_id, s.member_order, s.current_index
		FROM chore_rotation_states s
		JOIN chores c ON c.id = s.chore_id
		WHERE c.group_id = $1
	`, groupID)
	if err != nil {
		return nil, fmt.Errorf("failed to get rotation states: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (s models.ChoreRotationState, err error) {
		err = row.Scan(&s.ID, &s.ChoreID, &s.MemberOrder, &s.CurrentIndex)
		return s, err
	})
}

func movingRotation(state *models.ChoreRotationState) trip.Statement {
	return trip.Some(notFound("rotation state"), `
		UPDATE chore_rotation_states
		SET member_order = $1, current_index = $2
		WHERE id = $3
	`, state.MemberOrder, state.CurrentIndex, state.ID)
}

// BulkUpdateRotationStates updates member_order and current_index for multiple
// rotation states in one transaction. Each row is its own UPDATE: member
// orders differ in length, and Postgres cannot unnest a ragged uuid[][] into
// one array per row (unnest flattens a multidimensional array to elements).
func (r *ChoreRepository) BulkUpdateRotationStates(ctx context.Context, states []models.ChoreRotationState) error {
	if len(states) == 0 {
		return nil
	}
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("bulk update rotation states: begin: %w", err)
	}
	defer tx.Rollback(ctx)

	// The household and the chores before their rotations, as leaving and
	// deleting a chore take them.
	choreIDs := make([]uuid.UUID, len(states))
	for i, s := range states {
		choreIDs[i] = s.ChoreID
	}
	if _, err := tx.Exec(ctx, `
		SELECT 1 FROM groups g JOIN chores c ON c.group_id = g.id WHERE c.id = ANY($1) FOR NO KEY UPDATE OF g FOR KEY SHARE OF c
	`, choreIDs); err != nil {
		return fmt.Errorf("bulk update rotation states: lock household: %w", err)
	}
	for _, s := range states {
		if _, err := tx.Exec(ctx, `
			UPDATE chore_rotation_states
			SET member_order = $1, current_index = $2
			WHERE id = $3
		`, s.MemberOrder, s.CurrentIndex, s.ID); err != nil {
			return fmt.Errorf("bulk update rotation states: %w", err)
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("bulk update rotation states: commit: %w", err)
	}
	return nil
}

// CreateAssignment inserts a new chore assignment.
func (r *ChoreRepository) CreateAssignment(ctx context.Context, assignment *models.ChoreAssignment) error {
	insert := insertingTurn(assignment)
	if assignment.Status != "pending" {
		return insert.Run(ctx, r.pool)
	}
	return r.saveTurns(ctx, assignment.ChoreID, &assignment.UserID, insert)
}

// GiveTurn inserts a chore's next turn and moves its rotation to state.
func (r *ChoreRepository) GiveTurn(ctx context.Context, state *models.ChoreRotationState, turn *models.ChoreAssignment) error {
	return r.saveTurns(ctx, turn.ChoreID, &turn.UserID, movingRotation(state), insertingTurn(turn))
}

// RecordExecution inserts a finished turn of a chore that is nobody's, with
// who did it when it was done.
func (r *ChoreRepository) RecordExecution(ctx context.Context, turn *models.ChoreAssignment, completion *models.ChoreCompletion) error {
	save := []trip.Statement{insertingTurn(turn)}
	if completion != nil {
		completion.AssignmentID = turn.ID
		save = append(save, insertingCompletion(completion))
	}
	return trip.Save(ctx, r.pool, append(save, clearingTicks(turn.ID))...)
}

func insertingTurn(a *models.ChoreAssignment) trip.Statement {
	a.ID = uuid.New()
	return trip.Statement{SQL: `
		INSERT INTO chore_assignments (id, chore_id, user_id, status, due_date, assigned_at, completed_at, skip_reason)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
	`, Args: []any{a.ID, a.ChoreID, a.UserID, a.Status, a.DueDate, a.AssignedAt, a.CompletedAt, a.SkipReason}}
}

// errMovedOut: the person a turn is left with does not live there.
var errMovedOut = errors.New("the turn's holder has moved out")

// saveTurns makes changes to the turns of choreID, all or none, with the
// household's turns locked against anyone else's. holder, unless nil, is whom
// they leave a turn still to do with; when that person does not live there
// (they left while it was being worked out, or an undo put back a turn they
// once did) it is passed on, as nobody would ever do it.
func (r *ChoreRepository) saveTurns(ctx context.Context, choreID uuid.UUID, holder *uuid.UUID, changes ...trip.Statement) error {
	changes = append([]trip.Statement{{SQL: lockTurnsOf, Args: []any{choreID}}}, changes...)
	if holder == nil {
		return trip.Save(ctx, r.pool, changes...)
	}
	err := trip.Save(ctx, r.pool, append(changes, trip.Check(errMovedOut, `EXISTS (
		SELECT 1 FROM group_memberships gm JOIN chores c ON c.group_id = gm.group_id
		WHERE c.id = $1 AND gm.user_id = $2 AND gm.left_at IS NULL)`, choreID, *holder))...)
	if !errors.Is(err, errMovedOut) {
		return err
	}
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin give turn: %w", err)
	}
	defer tx.Rollback(ctx)
	if err := trip.Owe(ctx, tx, changes...); err != nil {
		return err
	}
	var groupID uuid.UUID
	if err := tx.QueryRow(ctx, `SELECT group_id FROM chores WHERE id = $1`, choreID).Scan(&groupID); err != nil {
		return fmt.Errorf("household of chore: %w", err)
	}
	return trip.Finish(ctx, tx, passingOnFormerMembersTurns(groupID)...)
}

// ListAssignments retrieves assignments for a chore with pagination.
func (r *ChoreRepository) ListAssignments(ctx context.Context, choreID uuid.UUID, limit, offset int) ([]models.ChoreAssignment, error) {
	query := `
		SELECT id, chore_id, user_id, status, due_date, assigned_at, completed_at, skip_reason, week_on::text, shared_with,
			(SELECT cc.completed_by FROM chore_completions cc
			 WHERE cc.assignment_id = chore_assignments.id
			 ORDER BY cc.completed_at DESC LIMIT 1)
		FROM chore_assignments
		WHERE chore_id = $1
		ORDER BY assigned_at DESC, id DESC
		LIMIT $2 OFFSET $3
	`
	limit = clampLimit(limit)
	rows, err := r.pool.Query(ctx, query, choreID, limit, offset)
	if err != nil {
		return nil, fmt.Errorf("failed to list assignments: %w", err)
	}
	defer rows.Close()

	var assignments []models.ChoreAssignment
	for rows.Next() {
		var a models.ChoreAssignment
		if err := rows.Scan(
			&a.ID, &a.ChoreID, &a.UserID, &a.Status,
			&a.DueDate, &a.AssignedAt, &a.CompletedAt, &a.SkipReason, &a.WeekOn, &a.SharedWith, &a.CompletedBy,
		); err != nil {
			return nil, fmt.Errorf("failed to scan assignment: %w", err)
		}
		assignments = append(assignments, a)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("assignment rows error: %w", err)
	}
	return assignments, nil
}

// UpdateAssignment updates a chore assignment. A completion records that an
// assignment was done, so an assignment set to any other status (undo puts
// it back to pending) loses its completion in the same statement, and stops
// counting in the chore's history, the household's load and the feed. A turn
// given a new holder or due date is a turn to remind again; one put back by
// an undo was reminded already.
//
// change, unless nil, tells the household's feed about it.
func (r *ChoreRepository) UpdateAssignment(ctx context.Context, assignment *models.ChoreAssignment, change *models.ChoreTurnChange) error {
	save := append([]trip.Statement{updatingTurn(assignment)}, turnChanged(change)...)
	if assignment.Status != "pending" {
		return trip.Save(ctx, r.pool, save...)
	}
	return r.saveTurns(ctx, assignment.ChoreID, &assignment.UserID, save...)
}

// HandTurnOn is UpdateAssignment for a turn given to someone else, who
// changes places in the rotation with whoever had it: state is the rotation
// after that.
func (r *ChoreRepository) HandTurnOn(ctx context.Context, assignment *models.ChoreAssignment, state *models.ChoreRotationState, change *models.ChoreTurnChange) error {
	save := append([]trip.Statement{updatingTurn(assignment), movingRotation(state)}, turnChanged(change)...)
	return r.saveTurns(ctx, assignment.ChoreID, &assignment.UserID, save...)
}

// ChorePasts reads what a household did about each of its chores since then.
func (r *ChoreRepository) ChorePasts(ctx context.Context, groupID uuid.UUID, since time.Time) (map[uuid.UUID]models.ChorePast, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT c.id, c.offers_declined, c.offer_answered_at, m.done_by, m.done_at, m.turns, m.holders
		FROM chores c
		LEFT JOIN (
			SELECT ca.chore_id,
				array_agg(cc.completed_by ORDER BY cc.completed_at, cc.id) AS done_by,
				array_agg(cc.completed_at ORDER BY cc.completed_at, cc.id) AS done_at,
				array_agg(ca.id ORDER BY cc.completed_at, cc.id) AS turns,
				-- One of two who share an area did their own.
				array_agg(CASE WHEN cc.completed_by = ANY(ca.shared_with) THEN cc.completed_by ELSE ca.user_id END
					ORDER BY cc.completed_at, cc.id) AS holders
			FROM chore_completions cc
			JOIN chore_assignments ca ON ca.id = cc.assignment_id
			WHERE cc.group_id = $1 AND cc.completed_at >= $2
			GROUP BY ca.chore_id
		) m ON m.chore_id = c.id
		WHERE c.group_id = $1 AND `+notGone+`
	`, groupID, since)
	if err != nil {
		return nil, fmt.Errorf("failed to read what was done: %w", err)
	}
	defer rows.Close()
	pasts := map[uuid.UUID]models.ChorePast{}
	for rows.Next() {
		var id uuid.UUID
		var past models.ChorePast
		var by, turns, holders []uuid.UUID
		var at []time.Time
		if err := rows.Scan(&id, &past.Declined, &past.AnsweredAt, &by, &at, &turns, &holders); err != nil {
			return nil, fmt.Errorf("failed to scan what was done: %w", err)
		}
		for i := range by {
			past.Marks = append(past.Marks, choreschedule.Mark{By: by[i], Turn: turns[i], Holder: holders[i], At: at[i]})
		}
		pasts[id] = past
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("what was done rows error: %w", err)
	}
	return pasts, nil
}

// ListThanks reads who said thanks since then for which done turns of a
// household, first to last.
func (r *ChoreRepository) ListThanks(ctx context.Context, groupID uuid.UUID, since time.Time) (map[uuid.UUID][]uuid.UUID, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT assignment_id, user_id FROM chore_thanks
		WHERE group_id = $1 AND created_at >= $2
		ORDER BY created_at, user_id
	`, groupID, since)
	if err != nil {
		return nil, fmt.Errorf("failed to list thanks: %w", err)
	}
	defer rows.Close()
	thanks := map[uuid.UUID][]uuid.UUID{}
	for rows.Next() {
		var turn, from uuid.UUID
		if err := rows.Scan(&turn, &from); err != nil {
			return nil, fmt.Errorf("failed to scan thanks: %w", err)
		}
		thanks[turn] = append(thanks[turn], from)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("thanks rows error: %w", err)
	}
	return thanks, nil
}

// GetTurnOf reads one turn of a chore, with who did it.
func (r *ChoreRepository) GetTurnOf(ctx context.Context, choreID, turnID uuid.UUID) (*models.ChoreAssignment, error) {
	turn := models.ChoreAssignment{ID: turnID, ChoreID: choreID}
	err := r.pool.QueryRow(ctx, `
		SELECT a.user_id, a.status, a.completed_at,
			(SELECT cc.completed_by FROM chore_completions cc WHERE cc.assignment_id = a.id LIMIT 1)
		FROM chore_assignments a
		WHERE a.id = $1 AND a.chore_id = $2
	`, turnID, choreID).Scan(&turn.UserID, &turn.Status, &turn.CompletedAt, &turn.CompletedBy)
	if err != nil {
		return nil, fmt.Errorf("failed to get turn: %w", err)
	}
	return &turn, nil
}

// GiveThanks keeps that from says thanks for a done turn of choreID: once,
// and not for one that was taken back meanwhile.
func (r *ChoreRepository) GiveThanks(ctx context.Context, choreID, turnID, from uuid.UUID) error {
	return trip.Save(ctx, r.pool, trip.Statement{SQL: lockTurnsOf, Args: []any{choreID}}, trip.Statement{SQL: `
		INSERT INTO chore_thanks (assignment_id, user_id, group_id)
		SELECT cc.assignment_id, $2, cc.group_id
		FROM chore_completions cc
		WHERE cc.assignment_id = $1 AND cc.completed_by <> $2
		ON CONFLICT DO NOTHING`, Args: []any{turnID, from}})
}

// TakeThanksBack is GiveThanks undone.
func (r *ChoreRepository) TakeThanksBack(ctx context.Context, turnID, from uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `DELETE FROM chore_thanks WHERE assignment_id = $1 AND user_id = $2`, turnID, from)
	return err
}

// AnswerChoreOffer keeps that an offer about a chore was answered, and with
// declined which one never to make again.
func (r *ChoreRepository) AnswerChoreOffer(ctx context.Context, choreID uuid.UUID, declined string) error {
	_, err := r.pool.Exec(ctx, `
		UPDATE chores SET offer_answered_at = NOW(),
			offers_declined = CASE WHEN $2 = '' OR $2 = ANY(offers_declined) THEN offers_declined
				ELSE array_append(offers_declined, $2) END
		WHERE id = $1
	`, choreID, declined)
	return err
}

func updatingTurn(a *models.ChoreAssignment) trip.Statement {
	return trip.Statement{SQL: `
		WITH updated AS (
			UPDATE chore_assignments
			SET user_id = $1, status = $2, due_date = $3, completed_at = $4, skip_reason = $5,
				handed_from = CASE WHEN user_id = $1::uuid THEN handed_from ELSE $7::uuid END,
				handed_reason = CASE WHEN user_id = $1::uuid THEN handed_reason ELSE $8::text END,
				reminder_sent_at = CASE WHEN (user_id, due_date) IS NOT DISTINCT FROM ($1::uuid, $3::timestamptz)
					THEN reminder_sent_at END,
				reminder_claimed_at = CASE WHEN (user_id, due_date) IS NOT DISTINCT FROM ($1::uuid, $3::timestamptz)
					THEN reminder_claimed_at END
			WHERE id = $6
			RETURNING id, status
		), undone AS (
			DELETE FROM chore_completions cc
			USING updated u
			WHERE cc.assignment_id = u.id AND u.status <> 'completed'
		)
		SELECT 1 / COUNT(*) FROM updated
	`, Args: []any{a.UserID, a.Status, a.DueDate, a.CompletedAt, a.SkipReason, a.ID, a.HandedFrom, a.HandedReason}, Else: notFound("assignment")}
}

func turnChanged(c *models.ChoreTurnChange) []trip.Statement {
	if c == nil {
		return nil
	}
	return []trip.Statement{{SQL: `
		INSERT INTO chore_turn_changes (group_id, chore_id, kind, changed_by, assignee_before, assignee_after, due_after)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		Args: []any{c.GroupID, c.ChoreID, c.Kind, c.ChangedBy, c.AssigneeBefore, c.AssigneeAfter, c.DueAfter}}}
}

// ErrTurnMovedOn: a turn is no longer the open one it was read as.
var ErrTurnMovedOn = errors.New("the turn has moved on")

// UndoTurn makes a finished turn its holder's to do again (see
// UpdateAssignment). successor, unless nil, is the open turn finishing it
// started, which goes, and the rotation moves back to state. ErrTurnMovedOn
// when the successor is no longer open.
func (r *ChoreRepository) UndoTurn(ctx context.Context, finished, successor *models.ChoreAssignment, state *models.ChoreRotationState) error {
	var undo []trip.Statement
	if successor != nil {
		undo = append(undo, trip.Some(ErrTurnMovedOn,
			`DELETE FROM chore_assignments WHERE id = $1 AND status = 'pending'`, successor.ID), movingRotation(state))
	}
	return r.saveTurns(ctx, finished.ChoreID, &finished.UserID, append(undo, updatingTurn(finished),
		tickingAgain(finished.ID), trip.Statement{SQL: `DELETE FROM chore_thanks WHERE assignment_id = $1`, Args: []any{finished.ID}})...)
}

// clearingTicks leaves the parts of a chore to do again with its next turn,
// and keeps which were ticked with the turn that ended.
func clearingTicks(turnID uuid.UUID) trip.Statement {
	return trip.Statement{SQL: `
		WITH ended AS (
			UPDATE chore_assignments a
			SET ticks = COALESCE((SELECT array_agg(s.id) FROM chore_subtasks s WHERE s.chore_id = a.chore_id AND s.completed), '{}')
			WHERE a.id = $1
			RETURNING a.chore_id
		)
		UPDATE chore_subtasks s SET completed = FALSE, updated_at = NOW()
		FROM ended WHERE s.chore_id = ended.chore_id AND s.completed`, Args: []any{turnID}}
}

// tickingAgain is clearingTicks undone: the parts are ticked as they were when
// the turn ended. One that ended before the server kept them leaves them be.
func tickingAgain(turnID uuid.UUID) trip.Statement {
	return trip.Statement{SQL: `
		WITH again AS (
			UPDATE chore_assignments a SET ticks = NULL
			FROM (SELECT id, chore_id, ticks FROM chore_assignments WHERE id = $1) was
			WHERE a.id = was.id AND was.ticks IS NOT NULL
			RETURNING was.chore_id, was.ticks
		)
		UPDATE chore_subtasks s SET completed = s.id = ANY(again.ticks), updated_at = NOW()
		FROM again
		WHERE s.chore_id = again.chore_id AND s.completed <> (s.id = ANY(again.ticks))`, Args: []any{turnID}}
}

const lockTurnsOf = `
	SELECT g.id FROM groups g JOIN chores c ON c.group_id = g.id
	WHERE c.id = $1 FOR NO KEY UPDATE OF g FOR KEY SHARE OF c`

// lockTurnsBeside is lockTurnsOf by one of the chore's turns.
const lockTurnsBeside = `
	SELECT g.id FROM groups g JOIN chores c ON c.group_id = g.id
	WHERE c.id = (SELECT chore_id FROM chore_assignments WHERE id = $1)
	FOR NO KEY UPDATE OF g FOR KEY SHARE OF c`

// LockTurnsOf holds a chore against its deletion, and its household against
// someone leaving it, until the transaction ends, and returns the household.
// One at a time per household: passing on a former member's turns touches
// every chore of it, and two doing so would wait for each other. Taken before any turn is changed, as
// leaving does.
func LockTurnsOf(ctx context.Context, tx DBTX, choreID uuid.UUID) (uuid.UUID, error) {
	var groupID uuid.UUID
	err := tx.QueryRow(ctx, lockTurnsOf, choreID).Scan(&groupID)
	if err != nil {
		return uuid.Nil, fmt.Errorf("lock household of chore: %w", err)
	}
	return groupID, nil
}

// PassOnNewTurn gives a turn just made for userID to a housemate when they
// left while it was being worked out: nobody would ever do it.
func PassOnNewTurn(ctx context.Context, tx DBTX, groupID, userID uuid.UUID) error {
	var here bool
	if err := tx.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM group_memberships
			WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL)`, groupID, userID).Scan(&here); err != nil {
		return fmt.Errorf("check next turn's member: %w", err)
	}
	if here {
		return nil
	}
	return passOnFormerMembersChoreTurns(ctx, tx, []uuid.UUID{groupID})
}

// CompleteAssignmentAndAdvance atomically (a) CAS-completes/skips the given
// assignment, (b) records a completion if `completion` is non-nil, and
// (c) advances rotation (update state + create next assignment) if both
// `nextState` and `nextAssignment` are non-nil. Returns processed=false (no
// error) when the CAS matched no pending row (already processed / concurrent
// completion), leaving the DB untouched. change, unless nil, tells the
// household's feed about it.
func (r *ChoreRepository) CompleteAssignmentAndAdvance(
	ctx context.Context,
	assignmentID uuid.UUID,
	status string,
	completedAt time.Time,
	skipReason *string,
	completion *models.ChoreCompletion,
	nextState *models.ChoreRotationState,
	nextAssignment *models.ChoreAssignment,
	change *models.ChoreTurnChange,
) (processed bool, err error) {
	finish := []trip.Statement{trip.Some(ErrTurnMovedOn, `
		UPDATE chore_assignments
		SET status = $1, completed_at = $2, skip_reason = $3
		WHERE id = $4 AND status = 'pending'
	`, status, completedAt, skipReason, assignmentID), clearingTicks(assignmentID)}
	if completion != nil {
		finish = append(finish, insertingCompletion(completion))
	}
	finish = append(finish, turnChanged(change)...)
	if nextState != nil && nextAssignment != nil {
		err = r.saveTurns(ctx, nextAssignment.ChoreID, &nextAssignment.UserID,
			append(finish, movingRotation(nextState), insertingTurn(nextAssignment))...)
	} else {
		// No next turn (a one-off), but the household first all the same: the
		// completion names it, and someone leaving holds it as they wait for
		// this turn.
		err = trip.Save(ctx, r.pool, append([]trip.Statement{{SQL: lockTurnsBeside, Args: []any{assignmentID}}}, finish...)...)
	}
	if errors.Is(err, ErrTurnMovedOn) {
		return false, nil
	}
	return err == nil, err
}

// DeleteAssignment deletes an assignment by ID.
func (r *ChoreRepository) DeleteAssignment(ctx context.Context, id uuid.UUID) error {
	tag, err := r.pool.Exec(ctx, `DELETE FROM chore_assignments WHERE id = $1`, id)
	if err != nil {
		return fmt.Errorf("failed to delete assignment: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return notFound("assignment")
	}
	return nil
}

// TakeBackExecution removes a record that an unassigned chore was done, and
// ticks its parts as they were then.
func (r *ChoreRepository) TakeBackExecution(ctx context.Context, id uuid.UUID) error {
	return trip.Save(ctx, r.pool, tickingAgain(id),
		trip.Some(notFound("assignment"), `DELETE FROM chore_assignments WHERE id = $1`, id))
}

// insertChoreCompletion records a completion with its assignment's household
// ($1 id, $2 assignment, $3 completed by, $4 completed at, $5 notes). It
// inserts nothing for an assignment that does not exist.
const insertChoreCompletion = `
	INSERT INTO chore_completions (id, assignment_id, group_id, completed_by, completed_at, notes)
	SELECT $1, a.id, ch.group_id, $3, $4, $5
	FROM chore_assignments a
	JOIN chores ch ON ch.id = a.chore_id
	WHERE a.id = $2
`

func insertingCompletion(c *models.ChoreCompletion) trip.Statement {
	if c.ID == uuid.Nil {
		c.ID = uuid.New()
	}
	return trip.Statement{SQL: insertChoreCompletion, Args: []any{c.ID, c.AssignmentID, c.CompletedBy, c.CompletedAt, c.Notes}}
}

// GetPendingAssignmentByChore retrieves the most recent pending assignment for a chore.
func (r *ChoreRepository) GetPendingAssignmentByChore(ctx context.Context, choreID uuid.UUID) (*models.ChoreAssignment, error) {
	query := `
		SELECT id, chore_id, user_id, status, due_date, assigned_at, completed_at, skip_reason, week_on::text, shared_with
		FROM chore_assignments
		WHERE chore_id = $1 AND status = 'pending'
		ORDER BY assigned_at DESC
		LIMIT 1
	`
	var a models.ChoreAssignment
	err := r.pool.QueryRow(ctx, query, choreID).Scan(
		&a.ID, &a.ChoreID, &a.UserID, &a.Status,
		&a.DueDate, &a.AssignedAt, &a.CompletedAt, &a.SkipReason, &a.WeekOn, &a.SharedWith,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("pending assignment not found: %w", err)
		}
		return nil, fmt.Errorf("failed to get pending assignment: %w", err)
	}
	return &a, nil
}

// ListDueAssignmentsByGroup returns the pending assignments of a group's active
// chores due within the window; a paused chore's turn is not shown, nor an
// area of the cleaning plan, which has no day.
func (r *ChoreRepository) ListDueAssignmentsByGroup(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.ChoreAssignment, error) {
	query := `
		SELECT a.id, a.chore_id, a.user_id, a.status, a.due_date, a.assigned_at, a.completed_at, a.skip_reason, c.name
		FROM chores c
		-- One probe per chore of the household (a chore has at most one
		-- pending assignment, idx_chore_assignments_one_pending_per_chore).
		-- Starting from the due-date index instead reads every household's
		-- pending chore that falls in the window, and near-term windows hold
		-- most of them.
		-- LIMIT 1 keeps the planner from flattening it back into the join.
		JOIN LATERAL (
			SELECT a.id, a.chore_id, a.user_id, a.status, a.due_date, a.assigned_at, a.completed_at, a.skip_reason
			FROM chore_assignments a
			WHERE a.chore_id = c.id AND a.status = 'pending' AND a.due_date >= $2 AND a.due_date <= $3
			LIMIT 1
		) a ON true
		WHERE c.group_id = $1 AND c.is_active AND c.plan_id IS NULL
		ORDER BY a.due_date ASC
	`
	rows, err := r.pool.Query(ctx, query, groupID, from, to)
	if err != nil {
		return nil, fmt.Errorf("failed to list due assignments by group: %w", err)
	}
	defer rows.Close()

	var assignments []models.ChoreAssignment
	for rows.Next() {
		var a models.ChoreAssignment
		if err := rows.Scan(
			&a.ID, &a.ChoreID, &a.UserID, &a.Status,
			&a.DueDate, &a.AssignedAt, &a.CompletedAt, &a.SkipReason, &a.ChoreName,
		); err != nil {
			return nil, fmt.Errorf("failed to scan due assignment: %w", err)
		}
		assignments = append(assignments, a)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("due assignment rows error: %w", err)
	}
	return assignments, nil
}

// CreateSubtask inserts a new chore subtask.
func (r *ChoreRepository) CreateSubtask(ctx context.Context, subtask *models.ChoreSubtask) error {
	subtask.ID = uuid.New()
	query := `
		INSERT INTO chore_subtasks (id, chore_id, title, completed, position, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, NOW(), NOW())
		RETURNING created_at, updated_at
	`
	return r.pool.QueryRow(ctx, query,
		subtask.ID, subtask.ChoreID, subtask.Title, subtask.Completed, subtask.Position,
	).Scan(&subtask.CreatedAt, &subtask.UpdatedAt)
}

// GetSubtaskByID retrieves a subtask by ID.
func (r *ChoreRepository) GetSubtaskByID(ctx context.Context, id uuid.UUID) (*models.ChoreSubtask, error) {
	query := `
		SELECT ` + subtaskColumns + `
		FROM chore_subtasks s
		WHERE id = $1
	`
	var s models.ChoreSubtask
	err := scanSubtask(r.pool.QueryRow(ctx, query, id), &s)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("subtask not found: %w", err)
		}
		return nil, fmt.Errorf("failed to get subtask: %w", err)
	}
	return &s, nil
}

const subtaskColumns = `s.id, s.chore_id, s.title, s.completed, s.position, s.created_at, s.updated_at,
	CASE WHEN s.completed THEN s.ticked_by END, CASE WHEN s.completed THEN s.ticked_at END`

func scanSubtask(row pgx.Row, s *models.ChoreSubtask) error {
	return row.Scan(&s.ID, &s.ChoreID, &s.Title, &s.Completed, &s.Position,
		&s.CreatedAt, &s.UpdatedAt, &s.TickedBy, &s.TickedAt)
}

// ListSubtasksByChore retrieves subtasks for a chore ordered by position.
func (r *ChoreRepository) ListSubtasksByChore(ctx context.Context, choreID uuid.UUID) ([]models.ChoreSubtask, error) {
	return r.listSubtasks(ctx, `WHERE s.chore_id = $1`, choreID)
}

// ListSubtasksByGroup reads the subtasks of all of a household's chores, each
// chore's in their order.
func (r *ChoreRepository) ListSubtasksByGroup(ctx context.Context, groupID uuid.UUID) ([]models.ChoreSubtask, error) {
	return r.listSubtasks(ctx, `JOIN chores c ON c.id = s.chore_id WHERE c.group_id = $1 AND `+notGone, groupID)
}

func (r *ChoreRepository) listSubtasks(ctx context.Context, of string, id uuid.UUID) ([]models.ChoreSubtask, error) {
	rows, err := r.pool.Query(ctx, `SELECT `+subtaskColumns+` FROM chore_subtasks s `+of+` ORDER BY s.position, s.created_at, s.id`, id)
	if err != nil {
		return nil, fmt.Errorf("failed to list subtasks: %w", err)
	}
	defer rows.Close()

	var subtasks []models.ChoreSubtask
	for rows.Next() {
		var s models.ChoreSubtask
		if err := scanSubtask(rows, &s); err != nil {
			return nil, fmt.Errorf("failed to scan subtask: %w", err)
		}
		subtasks = append(subtasks, s)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("subtask rows error: %w", err)
	}
	return subtasks, nil
}

// UpdateSubtask makes changes to a subtask, and nothing else: a rename says
// nothing about its tick. ErrTurnMovedOn when the turn it was ticked for has
// ended.
func (r *ChoreRepository) UpdateSubtask(ctx context.Context, id uuid.UUID, changes models.SubtaskChanges) (*models.ChoreSubtask, error) {
	var s models.ChoreSubtask
	err := scanSubtask(r.pool.QueryRow(ctx, `
		UPDATE chore_subtasks s SET
			title = COALESCE($2, s.title), position = COALESCE($4, s.position), completed = COALESCE($3, s.completed),
			ticked_by = CASE WHEN $3 AND NOT s.completed THEN $5::uuid ELSE s.ticked_by END,
			ticked_at = CASE WHEN $3 AND NOT s.completed THEN $6::timestamptz ELSE s.ticked_at END,
			updated_at = NOW()
		WHERE s.id = $1 AND ($7::uuid IS NULL OR EXISTS (
			SELECT 1 FROM chore_assignments a WHERE a.id = $7 AND a.chore_id = s.chore_id AND a.status = 'pending'))
		RETURNING `+subtaskColumns,
		id, changes.Title, changes.Completed, changes.Position, changes.By, changes.At, changes.Turn), &s)
	switch {
	case errors.Is(err, pgx.ErrNoRows) && changes.Turn != nil:
		return nil, ErrTurnMovedOn
	case errors.Is(err, pgx.ErrNoRows):
		return nil, fmt.Errorf("subtask not found: %w", err)
	case err != nil:
		return nil, fmt.Errorf("failed to update subtask: %w", err)
	}
	return &s, nil
}

// ReorderSubtasks puts the chore's subtasks in the order of ids, all or none;
// ids are its own.
func (r *ChoreRepository) ReorderSubtasks(ctx context.Context, choreID uuid.UUID, ids []uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `
		UPDATE chore_subtasks cs SET position = o.nth - 1, updated_at = NOW()
		FROM unnest($2::uuid[]) WITH ORDINALITY AS o(id, nth)
		WHERE cs.id = o.id AND cs.chore_id = $1
	`, choreID, ids)
	if err != nil {
		return fmt.Errorf("failed to reorder subtasks: %w", err)
	}
	return nil
}

// DeleteSubtask deletes a subtask by ID.
func (r *ChoreRepository) DeleteSubtask(ctx context.Context, id uuid.UUID) error {
	tag, err := r.pool.Exec(ctx, `DELETE FROM chore_subtasks WHERE id = $1`, id)
	if err != nil {
		return fmt.Errorf("failed to delete subtask: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return notFound("subtask")
	}
	return nil
}
