package repositories

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// DeviceSyncEvent is one uploaded event of a device connection, naming its
// calendar by the device's own calendar id.
type DeviceSyncEvent struct {
	CalendarExternalID string
	Event              models.ExternalEvent
}

// ICSSyncRecord is the outcome of one ICS fetch, written to the connection.
type ICSSyncRecord struct {
	AttemptAt     time.Time
	Succeeded     bool
	ErrorCode     *string
	ETag          *string
	LastModified  *string
	FailureCount  int
	NextAttemptAt time.Time
}

// ExternalCalendarRepository stores members' synced calendars (plans: shared
// household calendars, migration 000082).
type ExternalCalendarRepository struct{ db DBTX }

func NewExternalCalendarRepository(db DBTX) *ExternalCalendarRepository {
	return &ExternalCalendarRepository{db: db}
}

const connectionColumns = `id, user_id, kind, name, device_id, ics_url_encrypted, last_synced_at, last_error,
	http_etag, http_last_modified, last_attempt_at, failure_count, next_attempt_at, content_hash, created_at, updated_at`

func scanConnection(row pgx.Row) (*models.CalendarConnection, error) {
	var c models.CalendarConnection
	if err := row.Scan(&c.ID, &c.UserID, &c.Kind, &c.Name, &c.DeviceID, &c.ICSURLEncrypted, &c.LastSyncedAt, &c.LastError,
		&c.HTTPETag, &c.HTTPLastModified, &c.LastAttemptAt, &c.FailureCount, &c.NextAttemptAt, &c.ContentHash,
		&c.CreatedAt, &c.UpdatedAt); err != nil {
		return nil, err
	}
	c.Calendars = []models.ExternalCalendar{}
	return &c, nil
}

func (r *ExternalCalendarRepository) CountConnections(ctx context.Context, userID uuid.UUID) (int, error) {
	var n int
	err := r.db.QueryRow(ctx, `SELECT count(*) FROM calendar_connections WHERE user_id = $1`, userID).Scan(&n)
	return n, err
}

// GetConnection returns the user's connection id (pgx.ErrNoRows when it is
// someone else's or gone), with its calendars and shares.
func (r *ExternalCalendarRepository) GetConnection(ctx context.Context, id, userID uuid.UUID) (*models.CalendarConnection, error) {
	return r.connection(ctx, userID, `id = $2`, id)
}

// GetDeviceConnection returns the user's connection for deviceID, or
// pgx.ErrNoRows.
func (r *ExternalCalendarRepository) GetDeviceConnection(ctx context.Context, userID uuid.UUID, deviceID string) (*models.CalendarConnection, error) {
	return r.connection(ctx, userID, `kind = 'device' AND device_id = $2`, deviceID)
}

func (r *ExternalCalendarRepository) connection(ctx context.Context, userID uuid.UUID, which string, arg any) (*models.CalendarConnection, error) {
	var c *models.CalendarConnection
	var cals []models.ExternalCalendar
	err := atOnce(ctx, r.db,
		func(ctx context.Context) (err error) {
			c, err = scanConnection(r.db.QueryRow(ctx,
				`SELECT `+connectionColumns+` FROM calendar_connections WHERE user_id = $1 AND `+which, userID, arg))
			return err
		},
		func(ctx context.Context) error {
			return r.readCalendars(ctx, &cals, userID,
				`c.connection_id = (SELECT id FROM calendar_connections WHERE user_id = $1 AND `+strings.ReplaceAll(which, "$2", "$3")+`)`, arg)
		})
	if err != nil {
		return nil, err
	}
	c.Calendars = cals
	return c, nil
}

// connectionNow reads one of the user's connections, with its calendars and
// shares, as the statements sent before it leave it.
func connectionNow(ctx context.Context, into *models.CalendarConnection, id, userID uuid.UUID) []trip.Statement {
	cals := new([]models.ExternalCalendar)
	return []trip.Statement{
		calendarsOf(ctx, cals, userID, `c.connection_id = $3`, id),
		{
			SQL: `SELECT ` + connectionColumns + ` FROM calendar_connections WHERE id = $1 AND user_id = $2`, Args: []any{id, userID},
			Scan: func(row pgx.Row) error {
				c, err := scanConnection(row)
				if err != nil {
					return err
				}
				*into = *c
				into.Calendars = *cals
				return nil
			},
		},
	}
}

// ListConnections returns all of the user's connections with calendars and
// shares, oldest first.
func (r *ExternalCalendarRepository) ListConnections(ctx context.Context, userID uuid.UUID) ([]models.CalendarConnection, error) {
	out := []models.CalendarConnection{}
	index := map[uuid.UUID]int{}
	var cals []models.ExternalCalendar
	err := atOnce(ctx, r.db,
		func(ctx context.Context) error {
			rows, err := r.db.Query(ctx,
				`SELECT `+connectionColumns+` FROM calendar_connections WHERE user_id = $1 ORDER BY created_at, id`, userID)
			if err != nil {
				return err
			}
			defer rows.Close()
			for rows.Next() {
				c, err := scanConnection(rows)
				if err != nil {
					return err
				}
				index[c.ID] = len(out)
				out = append(out, *c)
			}
			return rows.Err()
		},
		func(ctx context.Context) error { return r.readCalendars(ctx, &cals, userID, `true`) })
	if err != nil {
		return nil, err
	}
	for _, cal := range cals {
		if i, ok := index[cal.ConnectionID]; ok {
			out[i].Calendars = append(out[i].Calendars, cal)
		}
	}
	return out, nil
}

// calendarsOf reads those of the user's calendars that which picks (a
// condition on external_calendars c, its arguments from $3 on) with their
// shares. Shares with households the user no longer belongs to are left out:
// they show nothing.
func calendarsOf(ctx context.Context, into *[]models.ExternalCalendar, userID uuid.UUID, which string, args ...any) trip.Statement {
	return trip.Statement{
		SQL: `
		SELECT c.id, c.connection_id, c.user_id, c.external_id, c.name, c.color, s.group_id, s.visibility
		FROM external_calendars c
		LEFT JOIN (external_calendar_shares s
		     JOIN group_memberships gm ON gm.group_id = s.group_id AND gm.user_id = $1 AND ` + livesThere + `
		          AND ($2::uuid[] IS NULL OR gm.group_id = ANY($2))) ON s.calendar_id = c.id
		WHERE c.user_id = $1 AND ` + which + `
		ORDER BY c.name, c.id, s.created_at, s.group_id`,
		Args: append([]any{userID, groupScopeArg(ctx)}, args...),
		Rows: func(rows pgx.Rows) error {
			cals := []models.ExternalCalendar{}
			for rows.Next() {
				var c models.ExternalCalendar
				var group *uuid.UUID
				var visibility *string
				if err := rows.Scan(&c.ID, &c.ConnectionID, &c.UserID, &c.ExternalID, &c.Name, &c.Color, &group, &visibility); err != nil {
					return err
				}
				if n := len(cals); n == 0 || cals[n-1].ID != c.ID {
					c.Shares = []models.CalendarShare{}
					cals = append(cals, c)
				}
				if group != nil {
					last := &cals[len(cals)-1]
					last.Shares = append(last.Shares, models.CalendarShare{GroupID: *group, Visibility: *visibility})
				}
			}
			*into = cals
			return rows.Err()
		},
	}
}

func (r *ExternalCalendarRepository) readCalendars(ctx context.Context, into *[]models.ExternalCalendar, userID uuid.UUID, which string, args ...any) error {
	read := calendarsOf(ctx, into, userID, which, args...)
	rows, err := r.db.Query(ctx, read.SQL, read.Args...)
	if err != nil {
		return err
	}
	defer rows.Close()
	return read.Rows(rows)
}

// CreateICSConnection inserts an ICS connection with its one calendar and
// first events.
func (r *ExternalCalendarRepository) CreateICSConnection(ctx context.Context, c *models.CalendarConnection, cal *models.ExternalCalendar, events []models.ExternalEvent) error {
	return trip.Save(ctx, r.db,
		trip.Statement{SQL: `
		INSERT INTO calendar_connections (id, user_id, kind, name, ics_url_encrypted, last_synced_at, http_etag,
			http_last_modified, last_attempt_at, next_attempt_at, content_hash)
		VALUES ($1, $2, 'ics', $3, $4, $5, $6, $7, $8, $9, $10)`,
			Args: []any{c.ID, c.UserID, c.Name, c.ICSURLEncrypted, c.LastSyncedAt, c.HTTPETag, c.HTTPLastModified,
				c.LastAttemptAt, c.NextAttemptAt, c.ContentHash}},
		trip.Statement{SQL: `
		INSERT INTO external_calendars (id, connection_id, user_id, external_id, name, color)
		VALUES ($1, $2, $3, $4, $5, $6)`, Args: []any{cal.ID, c.ID, c.UserID, cal.ExternalID, cal.Name, cal.Color}},
		insertEvents(cal.ID, events))
}

// CreateDeviceConnection inserts a device connection and reads it back. A
// concurrent insert for the same device surfaces as a unique violation.
func (r *ExternalCalendarRepository) CreateDeviceConnection(ctx context.Context, c *models.CalendarConnection) error {
	made, err := scanConnection(r.db.QueryRow(ctx, `
		INSERT INTO calendar_connections (id, user_id, kind, name, device_id)
		VALUES ($1, $2, 'device', $3, $4)
		RETURNING `+connectionColumns, c.ID, c.UserID, c.Name, c.DeviceID))
	if err != nil {
		return err
	}
	*c = *made
	return nil
}

// RenameConnection names one of the user's connections and returns it as it
// then is, or pgx.ErrNoRows.
func (r *ExternalCalendarRepository) RenameConnection(ctx context.Context, id, userID uuid.UUID, name string) (*models.CalendarConnection, error) {
	var c models.CalendarConnection
	err := trip.Save(ctx, r.db, append([]trip.Statement{
		trip.Some(pgx.ErrNoRows, `UPDATE calendar_connections SET name = $3, updated_at = now() WHERE id = $1 AND user_id = $2`, id, userID, name),
	}, connectionNow(ctx, &c, id, userID)...)...)
	if err != nil {
		return nil, err
	}
	return &c, nil
}

// DeleteConnection removes one of the user's connections (pgx.ErrNoRows when
// there is none); calendars, shares, events and overrides go with it (FK
// cascade). It returns the households that saw something of it.
func (r *ExternalCalendarRepository) DeleteConnection(ctx context.Context, id, userID uuid.UUID) ([]uuid.UUID, error) {
	var groups []uuid.UUID
	err := trip.Save(ctx, r.db,
		sharedWith(&groups, connectionShares, id),
		trip.Some(pgx.ErrNoRows, `DELETE FROM calendar_connections WHERE id = $1 AND user_id = $2`, id, userID))
	return groups, err
}

// GetCalendar returns the user's calendar id with its shares, or
// pgx.ErrNoRows.
func (r *ExternalCalendarRepository) GetCalendar(ctx context.Context, id, userID uuid.UUID) (*models.ExternalCalendar, error) {
	var cals []models.ExternalCalendar
	if err := r.readCalendars(ctx, &cals, userID, `c.id = $3`, id); err != nil {
		return nil, err
	}
	if len(cals) == 0 {
		return nil, pgx.ErrNoRows
	}
	return &cals[0], nil
}

// connectionShares and calendarShares are the households that any calendar of
// a connection, or one calendar, is shared with.
const (
	connectionShares = `
		SELECT DISTINCT s.group_id FROM external_calendar_shares s
		JOIN external_calendars c ON c.id = s.calendar_id
		WHERE c.connection_id = $1`
	calendarShares = `SELECT group_id FROM external_calendar_shares WHERE calendar_id = $1`
)

// sharedWith reads connectionShares or calendarShares among other statements.
func sharedWith(into *[]uuid.UUID, shares string, id uuid.UUID) trip.Statement {
	return trip.Statement{SQL: shares, Args: []any{id}, Rows: func(rows pgx.Rows) (err error) {
		*into, err = pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
		return err
	}}
}

// ListShareGroupsForConnection returns the households any calendar of the
// connection is shared with.
func (r *ExternalCalendarRepository) ListShareGroupsForConnection(ctx context.Context, connID uuid.UUID) ([]uuid.UUID, error) {
	return r.listUUIDs(ctx, connectionShares, connID)
}

// ListShareGroupsForCalendar returns the households a calendar is shared with.
func (r *ExternalCalendarRepository) ListShareGroupsForCalendar(ctx context.Context, calendarID uuid.UUID) ([]uuid.UUID, error) {
	return r.listUUIDs(ctx, calendarShares, calendarID)
}

func (r *ExternalCalendarRepository) listUUIDs(ctx context.Context, query string, args ...any) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out = append(out, id)
	}
	return out, rows.Err()
}

// ReplaceShares makes shares the complete share list of one of the user's
// calendars, and returns the calendar as it then is.
func (r *ExternalCalendarRepository) ReplaceShares(ctx context.Context, calendarID, userID uuid.UUID, shares []models.CalendarShare) (*models.ExternalCalendar, error) {
	groups, visibilities := make([]uuid.UUID, len(shares)), make([]string, len(shares))
	for i, s := range shares {
		groups[i], visibilities[i] = s.GroupID, s.Visibility
	}
	var cals []models.ExternalCalendar
	err := trip.Save(ctx, r.db,
		trip.Check(pgx.ErrNoRows, `EXISTS (SELECT 1 FROM external_calendars WHERE id = $1 AND user_id = $2)`, calendarID, userID),
		trip.Statement{SQL: `SELECT 1 FROM groups WHERE id = ANY($1) ORDER BY id FOR KEY SHARE`, Args: []any{groups}},
		trip.Statement{SQL: `DELETE FROM external_calendar_shares WHERE calendar_id = $1`, Args: []any{calendarID}},
		trip.Statement{SQL: `
		INSERT INTO external_calendar_shares (calendar_id, group_id, visibility)
		SELECT $1, share.group_id, share.visibility FROM unnest($2::uuid[], $3::text[]) AS share(group_id, visibility)
		JOIN group_memberships m ON m.group_id = share.group_id AND m.user_id = $4 AND m.left_at IS NULL`,
			Args: []any{calendarID, groups, visibilities, userID}},
		calendarsOf(ctx, &cals, userID, `c.id = $3`, calendarID))
	if err != nil {
		return nil, err
	}
	if len(cals) == 0 {
		return nil, pgx.ErrNoRows
	}
	return &cals[0], nil
}

// SetOverride sets (or, with a nil visibility, clears) how an event of one of
// the user's calendars shows (pgx.ErrNoRows when the calendar is not theirs).
// It returns the households the calendar is shared with.
func (r *ExternalCalendarRepository) SetOverride(ctx context.Context, userID, calendarID uuid.UUID, externalUID string, visibility *string) ([]uuid.UUID, error) {
	change := trip.Statement{SQL: `
		DELETE FROM external_event_overrides WHERE calendar_id = $1 AND external_uid = $2 AND user_id = $3`,
		Args: []any{calendarID, externalUID, userID}}
	if visibility != nil {
		change = trip.Statement{SQL: `
		INSERT INTO external_event_overrides (user_id, calendar_id, external_uid, visibility)
		VALUES ($1, $2, $3, $4)
		ON CONFLICT (calendar_id, external_uid) DO UPDATE SET visibility = EXCLUDED.visibility, updated_at = now()`,
			Args: []any{userID, calendarID, externalUID, *visibility}}
	}
	var groups []uuid.UUID
	err := trip.Save(ctx, r.db,
		trip.Check(pgx.ErrNoRows, `EXISTS (SELECT 1 FROM external_calendars WHERE id = $1 AND user_id = $2)`, calendarID, userID),
		change,
		sharedWith(&groups, calendarShares, calendarID))
	return groups, err
}

// ListOverrides returns all of the user's event overrides, on calendars
// the user owns.
func (r *ExternalCalendarRepository) ListOverrides(ctx context.Context, userID uuid.UUID) ([]models.EventOverride, error) {
	rows, err := r.db.Query(ctx, `
		SELECT o.calendar_id, o.external_uid, o.visibility
		FROM external_event_overrides o
		JOIN external_calendars c ON c.id = o.calendar_id AND c.user_id = $1
		WHERE o.user_id = $1
		ORDER BY o.calendar_id, o.external_uid`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []models.EventOverride{}
	for rows.Next() {
		var o models.EventOverride
		if err := rows.Scan(&o.CalendarID, &o.ExternalUID, &o.Visibility); err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	return out, rows.Err()
}

// ReplaceCalendarEvents replaces every event of calendarID and records the
// connection's new content hash (nil clears it).
func (r *ExternalCalendarRepository) ReplaceCalendarEvents(ctx context.Context, connID, calendarID uuid.UUID, events []models.ExternalEvent, hash *string) error {
	return trip.Save(ctx, r.db,
		trip.Statement{SQL: `DELETE FROM external_events WHERE calendar_id = $1`, Args: []any{calendarID}},
		insertEvents(calendarID, events),
		trip.Statement{SQL: `UPDATE calendar_connections SET content_hash = $2, updated_at = now() WHERE id = $1`, Args: []any{connID, hash}})
}

// DeviceSync applies a device upload as a full replace: the listed
// calendars are upserted by external id (keeping their ids, shares and
// overrides), unlisted ones are deleted, and the connection's events are
// replaced. It returns the connection as it then is and the households its
// calendars are shared with; pgx.ErrNoRows when it is gone.
func (r *ExternalCalendarRepository) DeviceSync(ctx context.Context, connID, userID uuid.UUID, calendars []models.ExternalCalendar, events []DeviceSyncEvent, hash string, syncedAt time.Time) (*models.CalendarConnection, []uuid.UUID, error) {
	n := len(calendars)
	newIDs, externalIDs, names, colors := make([]uuid.UUID, n), make([]string, n), make([]string, n), make([]*string, n)
	for i, c := range calendars {
		newIDs[i], externalIDs[i], names[i], colors[i] = uuid.New(), c.ExternalID, c.Name, c.Color
	}
	var conn models.CalendarConnection
	var groups []uuid.UUID
	err := trip.Save(ctx, r.db, append([]trip.Statement{
		// First, so that a second upload of the same device waits for this one.
		trip.Some(pgx.ErrNoRows, `
		UPDATE calendar_connections SET content_hash = $3, last_synced_at = $4, last_error = NULL, updated_at = now()
		WHERE id = $1 AND user_id = $2`, connID, userID, hash, syncedAt),
		{SQL: `
		INSERT INTO external_calendars (id, connection_id, user_id, external_id, name, color)
		SELECT c.id, $1, $2, c.external_id, c.name, c.color
		FROM unnest($3::uuid[], $4::text[], $5::text[], $6::text[]) AS c(id, external_id, name, color)
		ON CONFLICT (connection_id, external_id)
		DO UPDATE SET name = EXCLUDED.name, color = EXCLUDED.color, updated_at = now()`,
			Args: []any{connID, userID, newIDs, externalIDs, names, colors}},
		{SQL: `DELETE FROM external_calendars WHERE connection_id = $1 AND NOT (external_id = ANY($2))`, Args: []any{connID, externalIDs}},
		{SQL: `DELETE FROM external_events WHERE calendar_id IN (SELECT id FROM external_calendars WHERE connection_id = $1)`, Args: []any{connID}},
		insertDeviceEvents(connID, events),
		sharedWith(&groups, connectionShares, connID),
	}, connectionNow(ctx, &conn, connID, userID)...)...)
	if err != nil {
		return nil, nil, err
	}
	return &conn, groups, nil
}

// insertEvents adds events to a calendar.
func insertEvents(calendarID uuid.UUID, events []models.ExternalEvent) trip.Statement {
	return insertEventsInto(`SELECT $1::uuid, NULL::text`, `true`, calendarID, len(events), func(i int) (string, models.ExternalEvent) { return "", events[i] })
}

// insertDeviceEvents adds events to the calendars of a connection, each to
// the one it names.
func insertDeviceEvents(connID uuid.UUID, events []DeviceSyncEvent) trip.Statement {
	return insertEventsInto(`SELECT id, external_id FROM external_calendars WHERE connection_id = $1`, `c.external_id = e.calendar`, connID,
		len(events), func(i int) (string, models.ExternalEvent) { return events[i].CalendarExternalID, events[i].Event })
}

func insertEventsInto(calendars, its string, id uuid.UUID, n int, event func(int) (string, models.ExternalEvent)) trip.Statement {
	ids, users := make([]uuid.UUID, n), make([]uuid.UUID, n)
	names, uids, titles := make([]string, n), make([]string, n), make([]*string, n)
	starts, ends := make([]time.Time, n), make([]time.Time, n)
	allDay, private, free := make([]bool, n), make([]bool, n), make([]bool, n)
	for i := range n {
		name, e := event(i)
		if e.ID == uuid.Nil {
			e.ID = uuid.New()
		}
		names[i], ids[i], users[i], uids[i], titles[i] = name, e.ID, e.UserID, e.ExternalUID, e.Title
		starts[i], ends[i], allDay[i], private[i], free[i] = e.StartsAt, e.EndsAt, e.AllDay, e.SourcePrivate, e.Free
	}
	return trip.Statement{SQL: `
		INSERT INTO external_events (id, calendar_id, user_id, external_uid, starts_at, ends_at, all_day, title, source_private, free)
		SELECT e.id, c.id, e.user_id, e.external_uid, e.starts_at, e.ends_at, e.all_day, e.title, e.source_private, e.free
		FROM unnest($2::text[], $3::uuid[], $4::uuid[], $5::text[], $6::timestamptz[], $7::timestamptz[], $8::bool[], $9::text[], $10::bool[], $11::bool[])
		     AS e(calendar, id, user_id, external_uid, starts_at, ends_at, all_day, title, source_private, free)
		JOIN (` + calendars + `) AS c(id, external_id) ON ` + its,
		Args: []any{id, names, ids, users, uids, starts, ends, allDay, titles, private, free}}
}

// RecordSyncResult writes an ICS fetch outcome. On success the error clears
// and last_synced_at moves; on failure the stored events stay.
func (r *ExternalCalendarRepository) RecordSyncResult(ctx context.Context, id uuid.UUID, rec ICSSyncRecord) error {
	if rec.Succeeded {
		_, err := r.db.Exec(ctx, `
			UPDATE calendar_connections
			SET last_attempt_at = $2, last_synced_at = $2, last_error = NULL, failure_count = 0,
			    next_attempt_at = $3, http_etag = $4, http_last_modified = $5, updated_at = now()
			WHERE id = $1`, id, rec.AttemptAt, rec.NextAttemptAt, rec.ETag, rec.LastModified)
		return err
	}
	_, err := r.db.Exec(ctx, `
		UPDATE calendar_connections
		SET last_attempt_at = $2, last_error = $3, failure_count = $4, next_attempt_at = $5, updated_at = now()
		WHERE id = $1`, id, rec.AttemptAt, rec.ErrorCode, rec.FailureCount, rec.NextAttemptAt)
	return err
}

// ClaimAttempt stamps last_attempt_at when the previous attempt is at
// least minGap old, so two manual syncs cannot run back to back. It reports
// whether the claim succeeded.
func (r *ExternalCalendarRepository) ClaimAttempt(ctx context.Context, id uuid.UUID, now time.Time, minGap time.Duration) (bool, error) {
	tag, err := r.db.Exec(ctx, `
		UPDATE calendar_connections SET last_attempt_at = $2
		WHERE id = $1 AND (last_attempt_at IS NULL OR last_attempt_at <= $3)`, id, now, now.Add(-minGap))
	if err != nil {
		return false, err
	}
	return tag.RowsAffected() == 1, nil
}

// icsClaimLease is how long a claimed feed stays with the node that claimed
// it. Its sync then records the real next attempt; a node that stops
// mid-sync leaves the feed due again once the lease ends.
const icsClaimLease = 10 * time.Minute

// ListDueICSConnections claims up to limit ICS connections whose next attempt
// is due, for this node alone: their next attempt moves past the lease, and
// rows another node is claiming at that moment are skipped. Every API node
// runs the refresh job at the same time.
func (r *ExternalCalendarRepository) ListDueICSConnections(ctx context.Context, now time.Time, limit int) ([]models.CalendarConnection, error) {
	rows, err := r.db.Query(ctx, `UPDATE calendar_connections SET next_attempt_at = $3
		WHERE id IN (
			SELECT id FROM calendar_connections
			WHERE kind = 'ics' AND (next_attempt_at IS NULL OR next_attempt_at <= $1)
			ORDER BY next_attempt_at NULLS FIRST LIMIT $2
			FOR UPDATE SKIP LOCKED)
		RETURNING `+connectionColumns, now, limit, now.Add(icsClaimLease))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []models.CalendarConnection
	for rows.Next() {
		c, err := scanConnection(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, *c)
	}
	return out, rows.Err()
}

// ListCalendarIDs returns the calendar ids of a connection.
func (r *ExternalCalendarRepository) ListCalendarIDs(ctx context.Context, connID uuid.UUID) ([]uuid.UUID, error) {
	return r.listUUIDs(ctx, `SELECT id FROM external_calendars WHERE connection_id = $1`, connID)
}

// ListOwnEvents returns the user's stored events overlapping [from, to),
// with titles and overrides: the owner's own view.
func (r *ExternalCalendarRepository) ListOwnEvents(ctx context.Context, userID uuid.UUID, from, to time.Time) ([]models.OwnEvent, error) {
	rows, err := r.db.Query(ctx, `
		SELECT e.calendar_id, e.external_uid, e.starts_at, e.ends_at, e.all_day, e.title, e.source_private, e.free, o.visibility
		FROM external_events e
		JOIN external_calendars c ON c.id = e.calendar_id AND c.user_id = $1
		LEFT JOIN external_event_overrides o ON o.calendar_id = e.calendar_id AND o.external_uid = e.external_uid
		WHERE e.user_id = $1 AND e.starts_at < $3 AND (e.ends_at > $2 OR (e.ends_at = e.starts_at AND e.starts_at >= $2))
		ORDER BY e.starts_at, e.external_uid
		LIMIT 20000`, userID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []models.OwnEvent{}
	for rows.Next() {
		var e models.OwnEvent
		if err := rows.Scan(&e.CalendarID, &e.ExternalUID, &e.StartsAt, &e.EndsAt, &e.AllDay, &e.Title, &e.SourcePrivate, &e.Free, &e.Override); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

// ListHouseholdEvents returns the events of calendars shared with groupID
// overlapping [from, to), with the share, the override and whether the
// owner is a current member of groupID (an active account with an admin or
// member role). The visibility rule is applied by the caller.
func (r *ExternalCalendarRepository) ListHouseholdEvents(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.HouseholdExternalEvent, error) {
	rows, err := r.db.Query(ctx, `
		SELECT e.id, e.calendar_id, c.user_id, e.external_uid, e.starts_at, e.ends_at, e.all_day, e.title,
		       e.source_private, e.free, s.visibility, o.visibility,
		       (gm.id IS NOT NULL AND u.deleted_at IS NULL) AS owner_is_member
		FROM external_calendar_shares s
		JOIN external_calendars c ON c.id = s.calendar_id
		JOIN external_events e ON e.calendar_id = c.id
		JOIN users u ON u.id = c.user_id
		LEFT JOIN group_memberships gm ON gm.group_id = s.group_id AND gm.user_id = c.user_id
		     AND gm.left_at IS NULL AND gm.role IN ('admin', 'member')
		LEFT JOIN external_event_overrides o ON o.calendar_id = e.calendar_id AND o.external_uid = e.external_uid
		WHERE s.group_id = $1 AND e.starts_at < $3 AND (e.ends_at > $2 OR (e.ends_at = e.starts_at AND e.starts_at >= $2))
		ORDER BY e.starts_at, e.id
		LIMIT 20000`, groupID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []models.HouseholdExternalEvent
	for rows.Next() {
		var h models.HouseholdExternalEvent
		e := &h.Event
		if err := rows.Scan(&e.ID, &e.CalendarID, &e.UserID, &e.ExternalUID, &e.StartsAt, &e.EndsAt, &e.AllDay, &e.Title,
			&e.SourcePrivate, &e.Free, &h.ShareVisibility, &h.Override, &h.OwnerIsMember); err != nil {
			return nil, err
		}
		out = append(out, h)
	}
	return out, rows.Err()
}

// TrimEvents deletes events that ended before before or start after after.
func (r *ExternalCalendarRepository) TrimEvents(ctx context.Context, before, after time.Time) (int64, error) {
	tag, err := r.db.Exec(ctx, `DELETE FROM external_events WHERE ends_at < $1 OR starts_at > $2`, before, after)
	if err != nil {
		return 0, err
	}
	return tag.RowsAffected(), nil
}
