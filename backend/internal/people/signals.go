package people

import (
	"context"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/repositories"
)

// Signals is what the rules and the pages know about one account, all from
// rows mitlist keeps anyway.
type Signals struct {
	ID           uuid.UUID
	Guest        bool
	Active       bool
	Locked       bool // a guest put to sleep for not coming (guest-cleanup)
	Confirmed    bool
	Google       bool
	Apple        bool
	Password     bool
	Language     string
	TimeZone     string
	Mailbox      string
	TestName     bool
	Created      time.Time
	LastSeen     time.Time
	DaysSeen     int
	SeenOn       []int32   // days since 1970, UTC, ascending
	BecameOn     time.Time // when a guest made an account of it
	LargestHome  int
	Homes        []int // people in each household they live in
	HomesMade    int
	Items        int
	FirstItem    time.Time
	Deeds        int // everything else they added or did
	Files        int
	StorageBytes int64
	Invites      int
	IPhone       bool
	Android      bool
	Browser      bool
	Paying       bool
	Burst        int
	BurstUsual   float64

	Label   Is
	LabelAt time.Time
}

// Off reports whether a person of the team switched the account off: a guest
// asleep is inactive too, but wakes up by coming back.
func (s *Signals) Off() bool { return !s.Active && !s.Locked }

// deeds are the tables that hold what people do, besides list items: who and
// when. Counted, never read.
var deeds = []struct{ Key, Who, When, Table string }{
	{"chores", "completed_by", "completed_at", "chore_completions"},
	{"expenses", "COALESCE(created_by, payer_id)", "created_at", "expenses"},
	{"payments", "created_by", "created_at", "settlements"},
	{"meals", "created_by", "created_at", "meal_plans"},
	{"recipes", "user_id", "created_at", "recipes"},
	{"notes", "user_id", "created_at", "pinwall_posts"},
}

// reader reads signals of everybody (ids nil) or of a few, as they stood at
// asOf. What was not kept (a language changed, an account upgraded) is
// today's.
type reader struct {
	db   repositories.DBTX
	asOf time.Time
	own  string
	ids  []uuid.UUID
}

// some narrows a query to the asked people. Written into the text only when
// needed, so that reading everybody stays one pass over each table.
func (r *reader) some(column string) string {
	if r.ids == nil {
		return " AND $2::uuid[] IS NULL"
	}
	return " AND " + column + " = ANY($2::uuid[])"
}

// homesOf narrows the household sizes to the households of the asked people.
func (r *reader) homesOf() string {
	if r.ids == nil {
		return ""
	}
	return " AND group_id IN (SELECT group_id FROM group_memberships WHERE user_id = ANY($2::uuid[]))"
}

// onTheirLists narrows list items to the lists of every household the asked
// people were ever in: who added an item has no index, since every tick would
// have to write into it (plans/074).
func (r *reader) onTheirLists() string {
	if r.ids == nil {
		return ""
	}
	return " AND list_id IN (SELECT l.id FROM lists l WHERE l.group_id IN (SELECT group_id FROM group_memberships WHERE user_id = ANY($2::uuid[])))"
}

func (r *reader) each(ctx context.Context, what, sql string, scan func(pgx.Rows) error) error {
	rows, err := r.db.Query(ctx, sql, r.asOf, r.ids)
	if err != nil {
		return fmt.Errorf("read %s: %w", what, err)
	}
	defer rows.Close()
	for rows.Next() {
		if err := scan(rows); err != nil {
			return fmt.Errorf("read %s: %w", what, err)
		}
	}
	if err := rows.Err(); err != nil {
		return fmt.Errorf("read %s: %w", what, err)
	}
	return nil
}

func (r *reader) read(ctx context.Context) ([]*Signals, error) {
	var all []*Signals
	byID := map[uuid.UUID]*Signals{}

	live := time.Since(r.asOf) < time.Hour
	err := r.each(ctx, "accounts", `
		SELECT u.id, u.is_guest, u.is_active, u.guest_locked_at IS NOT NULL, u.is_verified AND NOT u.email_unproven,
			u.password_hash <> '', CASE WHEN u.is_guest THEN '' ELSE u.email END,
			COALESCE(u.language, ''), COALESCE(u.time_zone, ''), u.created_at,
			GREATEST(u.created_at, u.last_active_at, u.guest_last_seen_at),
			COALESCE(l.label, ''), COALESCE(l.set_at, u.created_at)
		FROM users u LEFT JOIN people_labels l ON l.user_id = u.id
		WHERE u.deleted_at IS NULL AND u.created_at < $1`+r.some("u.id"), func(rows pgx.Rows) error {
		s := &Signals{}
		var email string
		var seen time.Time
		if err := rows.Scan(&s.ID, &s.Guest, &s.Active, &s.Locked, &s.Confirmed, &s.Password, &email,
			&s.Language, &s.TimeZone, &s.Created, &seen, &s.Label, &s.LabelAt); err != nil {
			return err
		}
		s.Mailbox, s.TestName = classify(email, r.own)
		s.LastSeen = s.Created
		if live {
			s.LastSeen = seen
		}
		s.Password = s.Password && !s.Guest
		all = append(all, s)
		byID[s.ID] = s
		return nil
	})
	if err != nil || len(all) == 0 {
		return all, err
	}

	// Every other query names a person first; people it does not know (left
	// or deleted since) are passed over.
	per := func(what, sql string, into func(s *Signals) []any, then func(s *Signals)) error {
		return r.each(ctx, what, sql, func(rows pgx.Rows) error {
			var who uuid.UUID
			first := make([]any, len(rows.FieldDescriptions()))
			first[0] = &who
			if err := rows.Scan(first...); err != nil {
				return err
			}
			s := byID[who]
			if s == nil {
				return nil
			}
			if err := rows.Scan(append([]any{nil}, into(s)...)...); err != nil {
				return err
			}
			if then != nil {
				then(s)
			}
			return nil
		})
	}

	// Every use renews a session within a quarter of an hour, so the days
	// with a session are the days someone was here. Ended ones are kept 90
	// days, which is as far back as this looks.
	var last, became *time.Time
	var wasGuest bool
	// One deed's count.
	var n int

	reads := []struct {
		what, sql string
		into      func(s *Signals) []any
		then      func(s *Signals)
	}{
		{"sign-in methods", `
			SELECT user_id, bool_or(provider = 'google'), bool_or(provider = 'apple') FROM oauth_accounts
			WHERE $1::timestamptz IS NOT NULL` + r.some("user_id") + ` GROUP BY user_id`,
			func(s *Signals) []any { return []any{&s.Google, &s.Apple} }, nil},
		{"days seen", `
			SELECT user_id, array_agg(DISTINCT (extract(epoch FROM created_at)::bigint / 86400)::int), max(created_at),
				min(created_at) FILTER (WHERE NOT roles @> '["guest"]'), bool_or(roles @> '["guest"]')
			FROM auth_sessions WHERE created_at < $1` + r.some("user_id") + ` GROUP BY user_id`,
			func(s *Signals) []any { return []any{&s.SeenOn, &last, &became, &wasGuest} }, func(s *Signals) {
				slices.Sort(s.SeenOn)
				if last != nil && last.After(s.LastSeen) {
					s.LastSeen = *last
				}
				if wasGuest && became != nil && !s.Guest {
					s.BecameOn = *became
				}
			}},
		{"households", `
			WITH home AS (
				SELECT group_id, count(*)::int AS n FROM group_memberships
				WHERE joined_at < $1 AND (left_at IS NULL OR left_at >= $1)` + r.homesOf() + `
				GROUP BY group_id
			)
			SELECT m.user_id, array_agg(home.n ORDER BY home.n DESC)
			FROM group_memberships m JOIN home ON home.group_id = m.group_id
			WHERE m.joined_at < $1 AND (m.left_at IS NULL OR m.left_at >= $1)` + r.some("m.user_id") + `
			GROUP BY m.user_id`,
			func(s *Signals) []any { return []any{&s.Homes} }, func(s *Signals) { s.LargestHome = s.Homes[0] }},
		{"households made", `
			SELECT created_by, count(*)::int FROM groups WHERE created_at < $1` + r.some("created_by") + ` GROUP BY created_by`,
			func(s *Signals) []any { return []any{&s.HomesMade} }, nil},
		{"items", `
			SELECT added_by, count(*)::int, min(created_at) FROM list_items
			WHERE created_at < $1 AND added_by IS NOT NULL` + r.some("added_by") + r.onTheirLists() + ` GROUP BY added_by`,
			func(s *Signals) []any { return []any{&s.Items, &s.FirstItem} }, nil},
		{"storage", `
			SELECT user_id, count(*)::int, sum(byte_size)::bigint FROM attachments
			WHERE status = 'ready' AND created_at < $1` + r.some("user_id") + ` GROUP BY user_id`,
			func(s *Signals) []any { return []any{&s.Files, &s.StorageBytes} }, nil},
		{"invites", `
			SELECT created_by, count(*)::int FROM group_invites
			WHERE created_by IS NOT NULL AND $1::timestamptz IS NOT NULL` + r.some("created_by") + ` GROUP BY created_by`,
			func(s *Signals) []any { return []any{&s.Invites} }, nil},
		{"devices", `
			SELECT user_id, bool_or(platform = 'ios'), bool_or(platform = 'android'), bool_or(platform = 'web') FROM (
				SELECT user_id, platform, created_at FROM device_tokens
				UNION ALL SELECT user_id, 'web', created_at FROM push_subscriptions
			) d WHERE created_at < $1` + r.some("user_id") + ` GROUP BY user_id`,
			func(s *Signals) []any { return []any{&s.IPhone, &s.Android, &s.Browser} }, nil},
		{"payments made", `
			SELECT user_id, true FROM billing_subscriptions
			WHERE status IN ('active', 'trialing') AND amount_cents > 0 AND created_at < $1
				AND (current_period_end IS NULL OR current_period_end > $1)` + r.some("user_id") + `
			UNION SELECT user_id, true FROM billing_supporter_purchases
			WHERE status = 'paid' AND created_at < $1` + r.some("user_id"),
			func(s *Signals) []any { return []any{&s.Paying} }, nil},
	}
	for _, d := range deeds {
		reads = append(reads, struct {
			what, sql string
			into      func(s *Signals) []any
			then      func(s *Signals)
		}{
			d.Key, fmt.Sprintf(`SELECT %[1]s, count(*)::int FROM %[2]s WHERE %[3]s < $1 AND %[1]s IS NOT NULL`, d.Who, d.Table, d.When) +
				r.some(d.Who) + " GROUP BY 1",
			func(*Signals) []any { return []any{&n} }, func(s *Signals) { s.Deeds += n },
		})
	}
	for _, q := range reads {
		if err := per(q.what, q.sql, q.into, q.then); err != nil {
			return nil, err
		}
	}
	for _, s := range all {
		s.DaysSeen = max(len(s.SeenOn), 1)
	}
	return all, r.bursts(ctx, all)
}

// bursts counts who started around the same time as each person, and how many
// usually do. Deleted accounts count too: they started then all the same.
func (r *reader) bursts(ctx context.Context, all []*Signals) error {
	from := r.asOf
	for _, s := range all {
		if s.Created.Before(from) {
			from = s.Created
		}
	}
	rows, err := r.db.Query(ctx, `SELECT created_at FROM users WHERE created_at >= $1 AND created_at < $2 ORDER BY created_at`,
		from.Add(-usualOver-burstWindow), r.asOf)
	if err != nil {
		return fmt.Errorf("read starts: %w", err)
	}
	starts, err := pgx.CollectRows(rows, pgx.RowTo[time.Time])
	if err != nil {
		return fmt.Errorf("read starts: %w", err)
	}
	for _, s := range all {
		s.Burst, s.BurstUsual = burst(starts, s.Created)
	}
	return nil
}

// usualOver is how far back "usual" looks.
const usualOver = 14 * day

// burst counts the starts within burstWindow of at, and how many a window of
// that length held on average over the two weeks before it.
func burst(starts []time.Time, at time.Time) (n int, usual float64) {
	index := func(t time.Time) int {
		i, _ := slices.BinarySearchFunc(starts, t, time.Time.Compare)
		return i
	}
	first := index(at.Add(-burstWindow))
	n = index(at.Add(burstWindow+1)) - first
	before := first - index(at.Add(-burstWindow-usualOver))
	return n, float64(before) * float64(2*burstWindow) / float64(usualOver)
}
