package repositories

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// ErrMembershipExists is returned when an active member is added again.
var ErrMembershipExists = errors.New("membership already exists")

// GroupRepository provides data access for groups and related entities.
type GroupRepository struct {
	pool DBTX
}

// NewGroupRepository creates a new GroupRepository.
func NewGroupRepository(pool DBTX) *GroupRepository {
	return &GroupRepository{pool: pool}
}

// WithTx runs fn with a transaction-scoped repository.
func (r *GroupRepository) WithTx(ctx context.Context, fn func(txRepo GroupRepo) error) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx) //nolint:errcheck // rollback after commit is a no-op

	if err := fn(NewGroupRepository(tx)); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// LockGroup serializes membership invariant checks for a group. It must be
// called from a transaction-scoped repository.
func (r *GroupRepository) LockGroup(ctx context.Context, groupID uuid.UUID) error {
	var id uuid.UUID
	return r.pool.QueryRow(ctx, `SELECT id FROM groups WHERE id = $1 FOR UPDATE`, groupID).Scan(&id)
}

// CreateGroup inserts a new group.
func (r *GroupRepository) CreateGroup(ctx context.Context, group *models.Group) error {
	return insertingGroup(group).Run(ctx, r.pool)
}

// CreateHousehold saves a new group with its first member, both or neither: a
// household saved without its first member is one nobody can open.
func (r *GroupRepository) CreateHousehold(ctx context.Context, group *models.Group, first *models.GroupMembership) error {
	group.ID = newIfNil(group.ID)
	first.GroupID = group.ID
	member, args := insertingMembership(first)
	return trip.Save(ctx, r.pool, insertingGroup(group), trip.Statement{SQL: member, Args: args})
}

func newIfNil(id uuid.UUID) uuid.UUID {
	if id == uuid.Nil {
		return uuid.New()
	}
	return id
}

func insertingGroup(group *models.Group) trip.Statement {
	group.ID = newIfNil(group.ID)
	now := time.Now().UTC()
	group.CreatedAt = now
	group.UpdatedAt = now
	return trip.Statement{SQL: `
		INSERT INTO groups (id, name, description, currency, chore_zones, created_by, created_at, updated_at, time_zone)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8,
		        COALESCE(NULLIF($9, ''), (SELECT time_zone FROM users WHERE id = $6)))
		RETURNING COALESCE(time_zone, 'UTC')`,
		Args: []any{group.ID, group.Name, group.Description, group.Currency, orNone(group.ChoreZones), group.CreatedBy, group.CreatedAt, group.UpdatedAt, group.TimeZone},
		Scan: func(row pgx.Row) error { return row.Scan(&group.TimeZone) }}
}

func orNone(zones []string) []string {
	if zones == nil {
		return []string{}
	}
	return zones
}

// GetGroupByID retrieves a group by its ID.
func (r *GroupRepository) GetGroupByID(ctx context.Context, id uuid.UUID) (*models.Group, error) {
	query := `
		SELECT id, name, description, currency, chore_zones, created_by, created_at, updated_at, household_time_zone(id)
		FROM groups
		WHERE id = $1
	`
	row := r.pool.QueryRow(ctx, query, id)

	var g models.Group
	err := row.Scan(&g.ID, &g.Name, &g.Description, &g.Currency, &g.ChoreZones, &g.CreatedBy, &g.CreatedAt, &g.UpdatedAt, &g.TimeZone)
	if err != nil {
		return nil, err
	}
	return &g, nil
}

// GetGroupByIDForUser retrieves a group only when userID has an active
// membership. Combining the lookup with the membership proof saves a database
// round trip on every authenticated group read.
func (r *GroupRepository) GetGroupByIDForUser(ctx context.Context, id, userID uuid.UUID) (*models.Group, error) {
	if !inGroupScope(ctx, id) {
		return nil, pgx.ErrNoRows
	}
	query := `
		SELECT g.id, g.name, g.description, g.currency, g.chore_zones, g.created_by, g.created_at, g.updated_at,
		       (SELECT count(*) FROM group_memberships am WHERE am.group_id = g.id AND am.left_at IS NULL)::int AS member_count,
		       household_time_zone(g.id)
		FROM groups g
		JOIN group_memberships gm ON gm.group_id = g.id
		WHERE g.id = $1 AND gm.user_id = $2 AND gm.left_at IS NULL
	`
	row := r.pool.QueryRow(ctx, query, id, userID)

	var g models.Group
	var members int
	err := row.Scan(&g.ID, &g.Name, &g.Description, &g.Currency, &g.ChoreZones, &g.CreatedBy, &g.CreatedAt, &g.UpdatedAt, &members, &g.TimeZone)
	if err != nil {
		return nil, err
	}
	g.MemberCount = &members
	return &g, nil
}

// ListGroupsByUser returns all groups a user is a member of.
func (r *GroupRepository) ListGroupsByUser(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Group, error) {
	if limit <= 0 {
		limit = 50
	}
	query := `
		SELECT g.id, g.name, g.description, g.currency, g.chore_zones, g.created_by, g.created_at, g.updated_at,
		       (SELECT count(*) FROM group_memberships am WHERE am.group_id = g.id AND am.left_at IS NULL)::int AS member_count,
		       household_time_zone(g.id)
		FROM groups g
		JOIN group_memberships gm ON g.id = gm.group_id
		WHERE gm.user_id = $1 AND gm.left_at IS NULL
		  AND ($4::uuid[] IS NULL OR gm.group_id = ANY($4))
		ORDER BY g.created_at DESC, g.id DESC
		LIMIT $2 OFFSET $3
	`
	rows, err := r.pool.Query(ctx, query, userID, limit, offset, groupScopeArg(ctx))
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var groups []models.Group
	for rows.Next() {
		var g models.Group
		var members int
		if err := rows.Scan(&g.ID, &g.Name, &g.Description, &g.Currency, &g.ChoreZones, &g.CreatedBy, &g.CreatedAt, &g.UpdatedAt, &members, &g.TimeZone); err != nil {
			return nil, err
		}
		g.MemberCount = &members
		groups = append(groups, g)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return groups, nil
}

// UpdateGroup updates an existing group.
func (r *GroupRepository) UpdateGroup(ctx context.Context, group *models.Group) error {
	return updatingGroup(group).Run(ctx, r.pool)
}

func updatingGroup(group *models.Group) trip.Statement {
	group.UpdatedAt = time.Now().UTC()
	return trip.Some(notFound("group"), `
		UPDATE groups
		SET name = $1, description = $2, currency = COALESCE($5, currency), chore_zones = $6, updated_at = $3
		WHERE id = $4`, group.Name, group.Description, group.UpdatedAt, group.ID, group.Currency, orNone(group.ChoreZones))
}

// GroupEdit is what goes with an edit of a group.
type GroupEdit struct {
	// NewCurrency refuses a new currency once money is recorded; nil when it
	// stays.
	NewCurrency error
	// TimeZone is a new one, nil when it stays.
	TimeZone *string
	// News is the feed's line about it, nil for none.
	News *models.HouseholdChange
}

// SaveGroup is UpdateGroup with what goes with it, all or nothing.
func (r *GroupRepository) SaveGroup(ctx context.Context, group *models.Group, with GroupEdit) error {
	// Held as whoever writes money, turns and bills holds it, before those rows.
	save := []trip.Statement{{SQL: `SELECT 1 FROM groups WHERE id = $1 FOR UPDATE`, Args: []any{group.ID}}}
	if with.NewCurrency != nil {
		// Stored amounts carry no currency of their own: every expense,
		// settlement and recurring expense counts in the household's. A new
		// currency would relabel what everyone owes, so it is chosen before any
		// money is recorded. The lock makes a first expense being added right
		// now either seen here or refused itself.
		save = append(save, trip.Check(with.NewCurrency, `NOT (`+moneyRecorded+`)`, group.ID))
	}
	save = append(save, updatingGroup(group))
	if with.TimeZone != nil {
		save = append(save, movingTimeZone(group.ID, *with.TimeZone)...)
	}
	if with.News != nil {
		save = append(save, householdChanged(*with.News))
	}
	return trip.Save(ctx, r.pool, save...)
}

// SetTimeZone gives a household its own time zone, which then no longer
// follows its members' devices.
//
// What is still to come keeps its day and time of day in the new zone: a turn
// due on Wednesday and rent due on the 1st stay there, instead of moving to
// the evening before.
func (r *GroupRepository) SetTimeZone(ctx context.Context, groupID uuid.UUID, zone string) error {
	// Held as whoever writes turns and bills holds it, before those rows.
	lock := trip.Statement{SQL: `SELECT 1 FROM groups WHERE id = $1 FOR UPDATE`, Args: []any{groupID}}
	return trip.Save(ctx, r.pool, append([]trip.Statement{lock}, movingTimeZone(groupID, zone)...)...)
}

// movingTimeZone sets the zone of a household that is locked, and moves the
// days it has planned with it.
func movingTimeZone(groupID uuid.UUID, zone string) []trip.Statement {
	old, args := kept("old_zone", "text"), []any{groupID, zone}
	moved := func(column string) string {
		return column + ` = (` + column + ` AT TIME ZONE ` + old + `) AT TIME ZONE $2`
	}
	return []trip.Statement{
		keeping("old_zone", `household_time_zone($1)`, groupID),
		{SQL: `UPDATE groups SET time_zone = $2, updated_at = NOW() WHERE id = $1`, Args: args},
		{SQL: `
			UPDATE chore_assignments a SET due_date = (a.due_date AT TIME ZONE ` + old + `) AT TIME ZONE $2
			FROM chores c
			WHERE c.id = a.chore_id AND c.group_id = $1 AND a.status = 'pending' AND c.frequency <> 'hourly' AND ` + old + ` <> $2`, Args: args},
		{SQL: `
			UPDATE chores SET ` + moved("start_date") + `
			WHERE group_id = $1 AND start_date IS NOT NULL AND frequency <> 'hourly' AND ` + old + ` <> $2`, Args: args},
		{SQL: `UPDATE recurring_expenses SET ` + moved("next_due") + ` WHERE group_id = $1 AND ` + old + ` <> $2`, Args: args},
	}
}

// HouseholdTimeZone is the IANA zone a household's days are counted in.
func (r *GroupRepository) HouseholdTimeZone(ctx context.Context, groupID uuid.UUID) (string, error) {
	var zone string
	err := r.pool.QueryRow(ctx, `SELECT household_time_zone($1)`, groupID).Scan(&zone)
	return zone, err
}

// HasMoneyRecords reports whether a household has recorded any expense,
// settlement or recurring expense, all of which count in its currency.
func (r *GroupRepository) HasMoneyRecords(ctx context.Context, groupID uuid.UUID) (bool, error) {
	var recorded bool
	err := r.pool.QueryRow(ctx, `SELECT `+moneyRecorded, groupID).Scan(&recorded)
	return recorded, err
}

const moneyRecorded = `EXISTS (SELECT 1 FROM expenses WHERE group_id = $1)
	OR EXISTS (SELECT 1 FROM settlements WHERE group_id = $1)
	OR EXISTS (SELECT 1 FROM recurring_expenses WHERE group_id = $1)`

// DeleteGroup hard-deletes a group by ID. Its attachments go with it; it
// returns their object keys so the caller deletes the stored files. Its
// notifications go too: the foreign key only clears their household, and a
// notification of no household stays in every former member's inbox.
//
// It refuses with ErrOthersLiveHere when more than one person lives there:
// someone who joined since the caller looked must not find it gone.
func (r *GroupRepository) DeleteGroup(ctx context.Context, id uuid.UUID) ([]string, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)
	// Held against joining, whose membership holds the household too; counted
	// after, so whoever got in first is seen.
	if _, err := tx.Exec(ctx, `SELECT 1 FROM groups WHERE id = $1 FOR UPDATE`, id); err != nil {
		return nil, err
	}
	var living int
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM group_memberships WHERE group_id = $1 AND left_at IS NULL`, id).Scan(&living); err != nil {
		return nil, err
	}
	if living > 1 {
		return nil, ErrOthersLiveHere
	}
	keys, err := DeleteGroupWith(ctx, tx, id)
	if err != nil {
		return nil, err
	}
	return keys, tx.Commit(ctx)
}

// ErrOthersLiveHere refuses to delete a household more than one person lives in.
var ErrOthersLiveHere = errors.New("others still live in this household")

// DeleteGroupWith is DeleteGroup on db, which may be a transaction (the
// abandoned household cleanup checks and deletes in one).
func DeleteGroupWith(ctx context.Context, db DBTX, id uuid.UUID) ([]string, error) {
	// The select reads the attachments as they were before this statement's
	// delete cascaded to them. An upload still in flight can land its file
	// after the delete: its key is also queued for a second delete once its
	// upload URL (5 minutes, 10 for a slow transfer) can no longer write.
	rows, err := db.Query(ctx, `
		WITH gone AS (DELETE FROM groups WHERE id = $1 RETURNING id),
		notes AS (DELETE FROM notifications WHERE group_id = $1),
		late AS (
			INSERT INTO stored_file_deletions (object_key, delete_after)
			SELECT a.object_key, NOW() + INTERVAL '30 minutes'
			FROM gone JOIN attachments a ON a.group_id = gone.id
			WHERE a.status = 'pending' AND a.object_key <> 'pending'
			ON CONFLICT (object_key) DO NOTHING
		)
		SELECT gone.id, a.object_key
		FROM gone LEFT JOIN attachments a ON a.group_id = gone.id`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	deleted := false
	var keys []string
	for rows.Next() {
		var gid uuid.UUID
		var key *string
		if err := rows.Scan(&gid, &key); err != nil {
			return nil, err
		}
		deleted = true
		if key != nil {
			keys = append(keys, *key)
		}
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if !deleted {
		return nil, notFound("group")
	}
	return keys, nil
}

// CreateMembership inserts a new group membership.
func (r *GroupRepository) CreateMembership(ctx context.Context, m *models.GroupMembership) error {
	sql, args := insertingMembership(m)
	if err := r.pool.QueryRow(ctx, sql, args...).Scan(&m.ID); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrMembershipExists
		}
		return err
	}
	return nil
}

// insertingMembership moves someone in and answers the membership's id; no row
// for who lives there already.
func insertingMembership(m *models.GroupMembership) (sql string, args []any) {
	m.ID = newIfNil(m.ID)
	if m.JoinedAt.IsZero() {
		m.JoinedAt = time.Now().UTC()
	}
	m.LeftAt = nil

	// A former member rejoining reactivates their old row (so history stays
	// attached to one membership) and keeps the day they first joined in
	// first_joined_at; joined_at is the current stay. An active member cannot
	// be inserted twice.
	return `
		INSERT INTO group_memberships (id, group_id, user_id, role, joined_at)
		VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (group_id, user_id) DO UPDATE
			SET role = EXCLUDED.role, joined_at = EXCLUDED.joined_at, left_at = NULL,
			    leaves_on = NULL, leave_reminded_on = NULL,
			    leave_requested_by = NULL, leave_requested_at = NULL, removed_by = NULL,
			    merged_into = NULL,
			    first_joined_at = COALESCE(group_memberships.first_joined_at, group_memberships.joined_at)
			WHERE group_memberships.left_at IS NOT NULL
		RETURNING id`, []any{m.ID, m.GroupID, m.UserID, m.Role, m.JoinedAt}
}

// GetMembership retrieves a membership by group and user ID.
func (r *GroupRepository) GetMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error) {
	if !inGroupScope(ctx, groupID) {
		return nil, pgx.ErrNoRows
	}
	query := `
		SELECT id, group_id, user_id, role, joined_at
		FROM group_memberships
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL
	`
	row := r.pool.QueryRow(ctx, query, groupID, userID)

	var m models.GroupMembership
	err := row.Scan(&m.ID, &m.GroupID, &m.UserID, &m.Role, &m.JoinedAt)
	if err != nil {
		return nil, err
	}
	return &m, nil
}

// UpdateMembership updates an existing membership.
func (r *GroupRepository) UpdateMembership(ctx context.Context, m *models.GroupMembership) error {
	query := `
		UPDATE group_memberships
		SET role = $1
		WHERE id = $2
	`
	_, err := r.pool.Exec(ctx, query, m.Role, m.ID)
	return err
}

// EndMembership retires a membership by ID. The row stays so the person's
// history in the group keeps resolving to their name; every active-member
// query filters on left_at IS NULL.
//
// The same statement deletes the person's calendar shares with that
// household, so rejoining later does not quietly start sharing their
// calendars again; they choose afresh. (Calendar reads also check
// membership at query time.)
func (r *GroupRepository) EndMembership(ctx context.Context, id uuid.UUID) error {
	_, err := endMemberships(ctx, r.pool, "id = $1", id)
	return err
}

// SetMemberStay sets the last day a temporary member stays in a household,
// or clears it (nil) so they stay. A changed day is reminded again. A day
// set this way replaces a "Moved out" asked about them (D-82).
func (r *GroupRepository) SetMemberStay(ctx context.Context, groupID, userID uuid.UUID, leavesOn *time.Time) error {
	tag, err := r.pool.Exec(ctx, `
		UPDATE group_memberships SET leaves_on = $3::date, leave_reminded_on = NULL,
		       leave_requested_by = NULL, leave_requested_at = NULL
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL`, groupID, userID, leavesOn)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// EndFinishedStays ends, in the caller's transaction, the memberships of
// temporary members whose last day is over in their household's time zone,
// through the same path as leaving (endMemberships), and returns who left.
// A household is never left empty: a stay ends only while someone else in it
// is staying on.
func EndFinishedStays(ctx context.Context, db DBTX, now time.Time) ([]EndedMembership, error) {
	return endMemberships(ctx, db, `leaves_on <= ($1::timestamptz AT TIME ZONE 'UTC')::date
		AND leaves_on < ($1::timestamptz AT TIME ZONE household_time_zone(group_memberships.group_id))::date
		AND EXISTS (
			SELECT 1 FROM group_memberships o
			WHERE o.group_id = group_memberships.group_id AND o.left_at IS NULL
			  AND o.user_id <> group_memberships.user_id
			  AND (o.leaves_on IS NULL
			       OR o.leaves_on >= ($1::timestamptz AT TIME ZONE household_time_zone(o.group_id))::date)
		)`, now)
}

// StayReminder is a temporary member whose last day is close, to be reminded
// to settle up.
type StayReminder struct {
	GroupID    uuid.UUID
	UserID     uuid.UUID
	GroupName  string
	LeaverName string
	LeavesOn   time.Time
}

// ClaimStayReminders marks, and returns, the temporary members whose last day
// is [daysBefore] days away or nearer in their household and who have not
// been reminded of that day, while their household is between [fromHour]
// and [toHour] o'clock. Each claimed day is reminded once, by one replica.
func ClaimStayReminders(ctx context.Context, db DBTX, now time.Time, daysBefore, fromHour, toHour int) ([]StayReminder, error) {
	rows, err := db.Query(ctx, `
		WITH due AS (
			SELECT gm.id, household_time_zone(gm.group_id) AS zone
			FROM group_memberships gm
			WHERE gm.left_at IS NULL AND gm.leaves_on IS NOT NULL
			  AND gm.leave_reminded_on IS DISTINCT FROM gm.leaves_on
			  AND gm.leaves_on <= ($1::timestamptz AT TIME ZONE 'UTC')::date + $2::int + 1
		), claimed AS (
			UPDATE group_memberships gm SET leave_reminded_on = gm.leaves_on
			FROM due
			WHERE gm.id = due.id
			  AND gm.leave_reminded_on IS DISTINCT FROM gm.leaves_on
			  AND gm.leaves_on - $2::int <= ($1::timestamptz AT TIME ZONE due.zone)::date
			  AND gm.leaves_on >= ($1::timestamptz AT TIME ZONE due.zone)::date
			  AND extract(hour FROM $1::timestamptz AT TIME ZONE due.zone) BETWEEN $3::int AND $4::int
			RETURNING gm.group_id, gm.user_id, gm.leaves_on
		)
		SELECT c.group_id, c.user_id, g.name, u.first_name, c.leaves_on
		FROM claimed c
		JOIN groups g ON g.id = c.group_id
		JOIN users u ON u.id = c.user_id
		ORDER BY c.group_id, c.user_id`, now, daysBefore, fromHour, toHour)
	if err != nil {
		return nil, fmt.Errorf("claim stay reminders: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (StayReminder, error) {
		var s StayReminder
		return s, row.Scan(&s.GroupID, &s.UserID, &s.GroupName, &s.LeaverName, &s.LeavesOn)
	})
}

// EndedMembership is a person who has just left a household.
type EndedMembership struct {
	GroupID uuid.UUID
	UserID  uuid.UUID
}

// EndAccountMemberships ends every household membership of accounts that are
// being deleted or retired, in the caller's transaction, and returns who left
// which household so the caller can tell those households once it commits.
func EndAccountMemberships(ctx context.Context, db DBTX, userIDs []uuid.UUID) ([]EndedMembership, error) {
	return endMemberships(ctx, db, "user_id = ANY($1)", userIDs)
}

// endMemberships ends the active memberships that match (a condition on
// group_memberships with one parameter) and the calendar shares that went
// with them, then settles the households they leave: the leavers' chore turns
// pass on (see passOnFormerMembersChoreTurns) and what they held is let go.
// Nobody is handed a role: a household has no admin (D-82), and who moved in
// first is read from the memberships that remain.
//
// The households are locked first, in id order, so two people leaving one
// household at once settle it one after the other.
func endMemberships(ctx context.Context, db DBTX, match string, arg any) ([]EndedMembership, error) {
	if _, err := db.Exec(ctx, `
		SELECT 1 FROM groups
		WHERE id IN (SELECT group_id FROM group_memberships WHERE left_at IS NULL AND `+match+`)
		ORDER BY id FOR UPDATE`, arg); err != nil {
		return nil, fmt.Errorf("lock households: %w", err)
	}
	rows, err := db.Query(ctx, `
		WITH ended AS (
			UPDATE group_memberships SET left_at = now() WHERE left_at IS NULL AND `+match+`
			RETURNING group_id, user_id
		), unshared AS (
			DELETE FROM external_calendar_shares s
			USING ended, external_calendars c
			WHERE s.calendar_id = c.id AND c.user_id = ended.user_id AND s.group_id = ended.group_id
		), home AS (
			-- Time away was this stay's: someone who rejoins starts at home.
			DELETE FROM member_away a
			USING ended
			WHERE a.group_id = ended.group_id AND a.user_id = ended.user_id
		)
		SELECT DISTINCT group_id, user_id FROM ended ORDER BY group_id, user_id`, arg)
	if err != nil {
		return nil, fmt.Errorf("end memberships: %w", err)
	}
	ended, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (EndedMembership, error) {
		var e EndedMembership
		return e, row.Scan(&e.GroupID, &e.UserID)
	})
	if err != nil || len(ended) == 0 {
		return nil, err
	}
	var groupIDs []uuid.UUID
	for _, e := range ended {
		if len(groupIDs) == 0 || groupIDs[len(groupIDs)-1] != e.GroupID {
			groupIDs = append(groupIDs, e.GroupID)
		}
	}
	if err := passOnFormerMembersChoreTurns(ctx, db, groupIDs); err != nil {
		return nil, err
	}
	if err := releaseFormerMembersHolds(ctx, db, ended); err != nil {
		return nil, err
	}
	return ended, nil
}

// releaseFormerMembersHolds lets go of what the people who just left were
// holding for the household: their claims on items (a ticked or
// deleted one too: an untick or an undo brings it back), and the
// dinners they were down to cook from the household's today on (a dinner
// they already cooked keeps their name).
func releaseFormerMembersHolds(ctx context.Context, db DBTX, ended []EndedMembership) error {
	groupIDs := make([]uuid.UUID, len(ended))
	userIDs := make([]uuid.UUID, len(ended))
	for i, e := range ended {
		groupIDs[i], userIDs[i] = e.GroupID, e.UserID
	}
	if _, err := db.Exec(ctx, `
		UPDATE list_items li
		SET claimed_by = NULL, claimed_at = NULL, updated_at = now()
		FROM lists l, unnest($1::uuid[], $2::uuid[]) AS e(group_id, user_id)
		WHERE li.claimed_by = e.user_id AND li.list_id = l.id AND l.group_id = e.group_id`, groupIDs, userIDs); err != nil {
		return fmt.Errorf("release former members' claims: %w", err)
	}
	if _, err := db.Exec(ctx, `
		UPDATE meal_plans mp
		SET cook_user_id = NULL, updated_at = now()
		FROM unnest($1::uuid[], $2::uuid[]) AS e(group_id, user_id)
		WHERE mp.group_id = e.group_id AND mp.cook_user_id = e.user_id
		  AND mp.date >= (now() AT TIME ZONE household_time_zone(mp.group_id))::date`, groupIDs, userIDs); err != nil {
		return fmt.Errorf("release former members' dinners: %w", err)
	}
	return nil
}

// passOnFormerMembersChoreTurns takes people who are no longer members out of
// the households' chore rotations, keeping whoever was due next due next, and
// gives each turn they still held to that next person, due when it was due.
// A turn with nobody left to take it is dropped, leaving the chore
// unassigned. Migration 000085 runs the same statements over every household.
func passOnFormerMembersChoreTurns(ctx context.Context, db DBTX, groupIDs []uuid.UUID) error {
	for _, s := range passingOnFormerMembersTurns(groupIDs...) {
		if err := s.Run(ctx, db); err != nil {
			return fmt.Errorf("pass on former members' chore turns: %w", err)
		}
	}
	return nil
}

func passingOnFormerMembersTurns(groupIDs ...uuid.UUID) (statements []trip.Statement) {
	for _, query := range []string{
		`
		WITH pruned AS (
			-- With nobody of the order left the chore is everyone's, or no one
			-- could ever finish it.
			SELECT s.id,
			       COALESCE(array_agg(o.uid ORDER BY o.pos) FILTER (WHERE gm.user_id IS NOT NULL),
			         (SELECT array_agg(h.user_id ORDER BY h.joined_at, h.user_id) FROM group_memberships h
			          WHERE h.group_id = c.group_id AND h.left_at IS NULL), '{}') AS kept,
			       count(*) FILTER (WHERE gm.user_id IS NOT NULL AND o.pos <= s.current_index) AS before
			FROM chore_rotation_states s
			JOIN chores c ON c.id = s.chore_id
			CROSS JOIN LATERAL unnest(s.member_order) WITH ORDINALITY AS o(uid, pos)
			LEFT JOIN group_memberships gm
			       ON gm.group_id = c.group_id AND gm.user_id = o.uid AND gm.left_at IS NULL
			WHERE c.group_id = ANY($1)
			GROUP BY s.id, c.group_id
			HAVING bool_or(gm.user_id IS NULL)
		)
		UPDATE chore_rotation_states s
		SET member_order = p.kept,
		    current_index = CASE WHEN cardinality(p.kept) = 0 THEN 0 ELSE p.before % cardinality(p.kept) END
		FROM pruned p
		WHERE s.id = p.id`,
		`
		WITH turn AS (
			SELECT a.id AS assignment_id, s.id AS state_id, s.member_order[s.current_index % cardinality(s.member_order) + 1] AS heir
			FROM chore_assignments a
			JOIN chores c ON c.id = a.chore_id
			JOIN chore_rotation_states s ON s.chore_id = c.id
			WHERE c.group_id = ANY($1) AND a.status = 'pending'
			  AND c.assignment_type <> 'no-assignment' AND cardinality(s.member_order) > 0
			  AND NOT EXISTS (
				SELECT 1 FROM group_memberships gm
				WHERE gm.group_id = c.group_id AND gm.user_id = a.user_id AND gm.left_at IS NULL
			  )
		), handed AS (
			UPDATE chore_assignments a
			SET user_id = t.heir, assigned_at = now(), reminder_sent_at = NULL, reminder_claimed_at = NULL,
				handed_from = NULL, handed_reason = NULL
			FROM turn t
			WHERE a.id = t.assignment_id
			RETURNING t.state_id
		)
		UPDATE chore_rotation_states s
		SET current_index = (s.current_index + 1) % cardinality(s.member_order)
		FROM handed h
		WHERE s.id = h.state_id`,
		`
		DELETE FROM chore_assignments a
		USING chores c
		WHERE a.chore_id = c.id AND c.group_id = ANY($1) AND a.status = 'pending'
		  AND NOT EXISTS (
			SELECT 1 FROM group_memberships gm
			WHERE gm.group_id = c.group_id AND gm.user_id = a.user_id AND gm.left_at IS NULL
		  )`,
	} {
		statements = append(statements, trip.Statement{SQL: query, Args: []any{groupIDs}})
	}
	return statements
}

// CreateInvite inserts a new group invite.
func (r *GroupRepository) CreateInvite(ctx context.Context, invite *models.GroupInvite) error {
	if invite.ID == uuid.Nil {
		invite.ID = uuid.New()
	}

	// A spoken code is unique among the codes that still work. One that has
	// been dead for a week (its 48 hours, or its invite, over) is let go
	// first, so the short code space is reused; in that week a stale code
	// still answers "expired" rather than opening another household.
	if invite.SpokenCode != nil {
		if _, err := r.pool.Exec(ctx, `
			UPDATE group_invites SET spoken_code = NULL
			WHERE spoken_code = $1
			  AND LEAST(expires_at, spoken_expires_at) < now() - INTERVAL '7 days'
		`, *invite.SpokenCode); err != nil {
			return err
		}
	}

	query := `
		INSERT INTO group_invites (id, group_id, code, expires_at, created_by, spoken_code, spoken_expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7)
	`
	_, err := r.pool.Exec(ctx, query,
		invite.ID, invite.GroupID, invite.Code, invite.ExpiresAt, invite.CreatedBy,
		invite.SpokenCode, invite.SpokenExpiresAt,
	)
	return err
}

// ExpireInvites ends every invite code of the household that still works.
// The codes stay, so a preview of one still names the household and says it
// has expired.
func (r *GroupRepository) ExpireInvites(ctx context.Context, groupID uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `UPDATE group_invites SET expires_at = now() WHERE group_id = $1 AND expires_at > now()`, groupID)
	return err
}

// GetInviteByCode retrieves an invite by its code or its spoken code (the
// caller normalizes case). Found by its spoken code, the invite's ExpiresAt
// is when that code stops working: its 48 hours, or the invite's own end if
// sooner.
func (r *GroupRepository) GetInviteByCode(ctx context.Context, code string) (*models.GroupInvite, error) {
	query := `
		SELECT id, group_id, code,
		       CASE WHEN code = $1 THEN expires_at
		            ELSE LEAST(expires_at, spoken_expires_at) END,
		       created_by, spoken_code, spoken_expires_at
		FROM group_invites
		WHERE code = $1 OR spoken_code = $1
		LIMIT 1
	`
	row := r.pool.QueryRow(ctx, query, code)

	var i models.GroupInvite
	err := row.Scan(&i.ID, &i.GroupID, &i.Code, &i.ExpiresAt, &i.CreatedBy, &i.SpokenCode, &i.SpokenExpiresAt)
	if err != nil {
		return nil, err
	}
	return &i, nil
}

// NewestOpenListID is the household's newest list that is not archived, the
// one someone who just joined is shown first; nil when it has none.
func (r *GroupRepository) NewestOpenListID(ctx context.Context, groupID uuid.UUID) (*uuid.UUID, error) {
	var id uuid.UUID
	err := r.pool.QueryRow(ctx, `
		SELECT id FROM lists
		WHERE group_id = $1 AND archived_at IS NULL
		ORDER BY created_at DESC, id DESC
		LIMIT 1
	`, groupID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &id, nil
}

// ListMembershipsByGroup returns the active memberships for a group, ordered by user_id for determinism.
func (r *GroupRepository) ListMembershipsByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMembership, error) {
	query := `
		SELECT id, group_id, user_id, role, joined_at
		FROM group_memberships
		WHERE group_id = $1 AND left_at IS NULL
		ORDER BY user_id ASC
	`
	rows, err := r.pool.Query(ctx, query, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var memberships []models.GroupMembership
	for rows.Next() {
		var m models.GroupMembership
		if err := rows.Scan(&m.ID, &m.GroupID, &m.UserID, &m.Role, &m.JoinedAt); err != nil {
			return nil, err
		}
		memberships = append(memberships, m)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return memberships, nil
}

// ListMemberProfilesByGroup returns member display information for a group.
// Former members are included, after the active ones, with LeftAt set: the
// finance summary and chore history still need their names.
func (r *GroupRepository) ListMemberProfilesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMemberProfile, error) {
	query := `
		SELECT u.id, trim(u.first_name || ' ' || u.last_name) AS display_name,
		       -- Older apps read role (D-82): the longest-standing member
		       -- living there is "admin", as they would have shown it.
		       CASE WHEN gm.left_at IS NULL AND row_number() OVER (
		                PARTITION BY gm.left_at IS NULL
		                ORDER BY COALESCE(gm.first_joined_at, gm.joined_at), gm.user_id) = 1
		            THEN 'admin' ELSE 'member' END,
		       EXISTS (
		           SELECT 1 FROM billing_supporter_purchases sp
		           WHERE sp.user_id = u.id AND sp.status = 'paid'
		       ) AS supporter,
		       gm.left_at, CASE WHEN gm.left_at IS NULL THEN to_char(gm.leaves_on, 'YYYY-MM-DD') END,
		       COALESCE(gm.first_joined_at, gm.joined_at), u.is_guest,
		       CASE WHEN u.is_guest THEN COALESCE(u.guest_last_seen_at, u.created_at) END,
		       CASE WHEN gm.left_at IS NULL THEN gm.leave_requested_by END,
		       CASE WHEN gm.left_at IS NULL THEN gm.leave_contested_at END,
		       CASE WHEN gm.left_at IS NOT NULL THEN gm.removed_by END,
		       CASE WHEN gm.left_at IS NOT NULL THEN gm.merged_into END
		FROM group_memberships gm
		JOIN users u ON u.id = gm.user_id
		WHERE gm.group_id = $1
		ORDER BY (gm.left_at IS NOT NULL) ASC, display_name ASC, u.id ASC
	`
	rows, err := r.pool.Query(ctx, query, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var profiles []models.GroupMemberProfile
	for rows.Next() {
		var p models.GroupMemberProfile
		if err := rows.Scan(&p.UserID, &p.DisplayName, &p.Role, &p.Supporter, &p.LeftAt, &p.LeavesOn,
			&p.FirstJoinedAt, &p.IsGuest, &p.LastSeenAt, &p.LeaveRequestedBy, &p.LeaveContestedAt, &p.RemovedBy, &p.MergedInto); err != nil {
			return nil, err
		}
		profiles = append(profiles, p)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return profiles, nil
}

// ListMemberEmailsByGroup returns, by user, the address and app language of
// all active members of a group. Used by the email notification channel
// without loading full user records. Soft-deleted users (deleted_at IS NOT NULL) are
// excluded, and so are unconfirmed addresses: nothing other than the
// verification code is mailed to an address nobody has proven.
func (r *GroupRepository) ListMemberEmailsByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]models.MemberEmail, error) {
	query := `
		SELECT gm.user_id, u.email, COALESCE(u.language, '')
		FROM group_memberships gm
		JOIN users u ON u.id = gm.user_id
		WHERE gm.group_id = $1
		  AND gm.left_at IS NULL
		  AND u.deleted_at IS NULL
		  AND u.is_verified
	`
	rows, err := r.pool.Query(ctx, query, groupID)
	if err != nil {
		return nil, fmt.Errorf("list member emails: %w", err)
	}
	defer rows.Close()

	out := make(map[uuid.UUID]models.MemberEmail)
	for rows.Next() {
		var userID uuid.UUID
		var member models.MemberEmail
		if err := rows.Scan(&userID, &member.Email, &member.Language); err != nil {
			return nil, fmt.Errorf("scan member email: %w", err)
		}
		out[userID] = member
	}
	return out, rows.Err()
}

// compile-time interface check helpers
var (
	_ = pgx.ErrNoRows
)

// ListMemberStanding returns the household's active members in move-in order
// (D-82): first move-in (a rejoin keeps it), ties by user id, each with
// whether they are a guest and when a guest was last seen, and any "Moved out"
// asked about them.
func (r *GroupRepository) ListMemberStanding(ctx context.Context, groupID uuid.UUID) ([]models.MemberStanding, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT gm.user_id, COALESCE(gm.first_joined_at, gm.joined_at), u.is_guest,
		       CASE WHEN u.is_guest THEN COALESCE(u.guest_last_seen_at, u.created_at) END,
		       gm.leaves_on::timestamp, gm.leave_requested_by, gm.leave_requested_at, gm.leave_contested_at
		FROM group_memberships gm
		JOIN users u ON u.id = gm.user_id
		WHERE gm.group_id = $1 AND gm.left_at IS NULL
		ORDER BY 2, gm.user_id`, groupID)
	if err != nil {
		return nil, fmt.Errorf("list member standing: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (models.MemberStanding, error) {
		var m models.MemberStanding
		err := row.Scan(&m.UserID, &m.MovedInAt, &m.IsGuest, &m.LastSeenAt, &m.LeavesOn,
			&m.LeaveRequestedBy, &m.LeaveRequestedAt, &m.LeaveContestedAt)
		return m, err
	})
}

// GetPastMembership returns userID's ended membership of groupID, or
// pgx.ErrNoRows when they never lived there or still do.
func (r *GroupRepository) GetPastMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.PastMembership, error) {
	if !inGroupScope(ctx, groupID) {
		return nil, pgx.ErrNoRows
	}
	var m models.PastMembership
	err := r.pool.QueryRow(ctx, `
		SELECT id, group_id, user_id, COALESCE(first_joined_at, joined_at), left_at, removed_by
		FROM group_memberships
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NOT NULL`, groupID, userID).
		Scan(&m.ID, &m.GroupID, &m.UserID, &m.MovedInAt, &m.LeftAt, &m.RemovedBy)
	if err != nil {
		return nil, err
	}
	return &m, nil
}

// RemoveMembership ends a membership the way leaving does and keeps who
// removed the person, for the 24-hour Undo and the feed.
func (r *GroupRepository) RemoveMembership(ctx context.Context, id, removedBy uuid.UUID) error {
	if _, err := endMemberships(ctx, r.pool, "id = $1", id); err != nil {
		return err
	}
	_, err := r.pool.Exec(ctx, `UPDATE group_memberships SET removed_by = $2 WHERE id = $1`, id, removedBy)
	return err
}

// RestoreMembership undoes a removal: the membership is active again with
// the move-in day and stay it had. pgx.ErrNoRows when it is not ended.
func (r *GroupRepository) RestoreMembership(ctx context.Context, id uuid.UUID) error {
	tag, err := r.pool.Exec(ctx, `
		UPDATE group_memberships
		SET left_at = NULL, removed_by = NULL, leaves_on = NULL, leave_reminded_on = NULL,
		    leave_requested_by = NULL, leave_requested_at = NULL
		WHERE id = $1 AND left_at IS NOT NULL`, id)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// AskMovedOut sets userID's last day to leavesOn as a "Moved out" askedBy
// asked (D-82). pgx.ErrNoRows when they do not live there.
func (r *GroupRepository) AskMovedOut(ctx context.Context, groupID, userID, askedBy uuid.UUID, leavesOn time.Time) error {
	tag, err := r.pool.Exec(ctx, `
		UPDATE group_memberships
		SET leaves_on = $3::date, leave_reminded_on = NULL,
		    leave_requested_by = $4, leave_requested_at = now()
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL`, groupID, userID, leavesOn, askedBy)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// EndMovedOutAsk takes back a "Moved out" asked about userID: they stay. When
// contested (they said "I still live here"), nobody may ask again for a while
// (leave_contested_at).
func (r *GroupRepository) EndMovedOutAsk(ctx context.Context, groupID, userID uuid.UUID, contested bool) error {
	tag, err := r.pool.Exec(ctx, `
		UPDATE group_memberships
		SET leaves_on = NULL, leave_reminded_on = NULL,
		    leave_requested_by = NULL, leave_requested_at = NULL,
		    leave_contested_at = CASE WHEN $3 THEN now() ELSE leave_contested_at END
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL AND leave_requested_by IS NOT NULL`,
		groupID, userID, contested)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return pgx.ErrNoRows
	}
	return nil
}

// RecordHouseholdChange keeps a change to the household for the feed.
func (r *GroupRepository) RecordHouseholdChange(ctx context.Context, c models.HouseholdChange) error {
	if err := householdChanged(c).Run(ctx, r.pool); err != nil {
		return fmt.Errorf("record household change: %w", err)
	}
	return nil
}

func householdChanged(c models.HouseholdChange) trip.Statement {
	var detail *string
	if c.Detail != "" {
		detail = &c.Detail
	}
	return trip.Statement{SQL: `
		INSERT INTO household_changes (group_id, kind, actor_id, target_user_id, title, detail, due_on)
		VALUES ($1, $2, $3, $4, $5, $6, $7::date)`,
		Args: []any{c.GroupID, c.Kind, c.ActorID, c.TargetUserID, c.Title, detail, c.DueOn}}
}

// ListFormerHouseholds returns the households userID used to live in and
// still has money in (an expense they paid or share, or a payment of
// theirs), newest departure first (D-82).
func (r *GroupRepository) ListFormerHouseholds(ctx context.Context, userID uuid.UUID) ([]models.FormerHousehold, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT g.id, g.name, g.currency, gm.left_at
		FROM group_memberships gm
		JOIN groups g ON g.id = gm.group_id
		WHERE gm.user_id = $1 AND gm.left_at IS NOT NULL
		  AND (EXISTS (SELECT 1 FROM expenses e WHERE e.group_id = g.id AND e.payer_id = $1)
		    OR EXISTS (SELECT 1 FROM splits s WHERE s.group_id = g.id AND s.user_id = $1)
		    OR EXISTS (SELECT 1 FROM settlements st WHERE st.group_id = g.id AND (st.from_user_id = $1 OR st.to_user_id = $1)))
		ORDER BY gm.left_at DESC, g.id`, userID)
	if err != nil {
		return nil, fmt.Errorf("list former households: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (models.FormerHousehold, error) {
		h := models.FormerHousehold{People: []models.MoneyPerson{}}
		err := row.Scan(&h.GroupID, &h.Name, &h.Currency, &h.LeftAt)
		return h, err
	})
}

// ListMoneyPeople names the people userID has money with in groupID: the
// payers and sharers of the expenses they are in, and the other side of
// their payments.
func (r *GroupRepository) ListMoneyPeople(ctx context.Context, groupID, userID uuid.UUID) ([]models.MoneyPerson, error) {
	rows, err := r.pool.Query(ctx, `
		WITH mine AS (
			SELECT e.id, e.payer_id FROM expenses e
			WHERE e.group_id = $1
			  AND (e.payer_id = $2 OR EXISTS (SELECT 1 FROM splits s WHERE s.expense_id = e.id AND s.user_id = $2))
		), people AS (
			SELECT payer_id AS id FROM mine
			UNION SELECT s.user_id FROM splits s JOIN mine ON mine.id = s.expense_id
			UNION SELECT CASE WHEN from_user_id = $2 THEN to_user_id ELSE from_user_id END
			      FROM settlements WHERE group_id = $1 AND (from_user_id = $2 OR to_user_id = $2)
		)
		SELECT u.id, trim(u.first_name || ' ' || u.last_name)
		FROM people JOIN users u ON u.id = people.id
		WHERE u.id <> $2
		ORDER BY 2, 1`, groupID, userID)
	if err != nil {
		return nil, fmt.Errorf("list money people: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (models.MoneyPerson, error) {
		var p models.MoneyPerson
		err := row.Scan(&p.UserID, &p.DisplayName)
		return p, err
	})
}
