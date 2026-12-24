package people

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The numbers of a day, sent to Staffroom once the day (UTC) is over. Counts
// of people, never a person.
//
// Tests, our own accounts and likely spam are counted once, under People, and
// left out of everything below it: a launch day's bots must not look like
// people coming back.

// Metric is one number, as Staffroom's intake takes it.
type Metric struct {
	Name  string `json:"name"`
	Label string `json:"label"`
	Group string `json:"group"`
	Unit  string `json:"unit"`
	Value int64  `json:"value"`
}

const (
	// backfill is how many missed days are made up for. Sessions, which say
	// who was here, are kept for 90 days after they end, and the last cohort
	// looks back 66.
	backfill = 24
	// enough people for a share of them to mean something.
	enough = 5
)

// Numbers counts and sends.
type Numbers struct {
	db   repositories.DBTX
	own  string
	url  string
	key  string
	log  *logger.Logger
	http *http.Client
	now  func() time.Time
}

// NewNumbers returns nil without STAFFROOM_URL.
func NewNumbers(cfg *config.Config, db repositories.DBTX, log *logger.Logger) *Numbers {
	if cfg.StaffroomURL == "" {
		return nil
	}
	return &Numbers{
		db: db, own: ownDomain(cfg.MailFromEmail), key: cfg.StaffroomMetricsKey, log: log, now: time.Now,
		url: strings.TrimRight(cfg.StaffroomURL, "/") + "/api/v1/intake/metrics",
		http: &http.Client{
			Timeout: 20 * time.Second,
			// A redirect would take the key along to wherever it points.
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		},
	}
}

// Run sends every finished day that was not sent yet, oldest first. It runs
// every hour, so a day missed while the server or Staffroom was away follows
// by itself. Both servers may send the same day: the second replaces the
// first with the same counts.
func (n *Numbers) Run() {
	ctx, cancel := context.WithTimeout(context.Background(), 9*time.Minute)
	defer cancel()
	days, err := n.owed(ctx)
	if err != nil {
		n.log.Error().Err(err).Msg("daily numbers: read which days are owed")
		return
	}
	for _, d := range days {
		if err := n.sendDay(ctx, d); err != nil {
			n.log.Error().Err(err).Str("day", d.Format(time.DateOnly)).Msg("daily numbers were not sent; trying again in an hour")
			return
		}
	}
	if len(days) > 0 {
		n.log.Info().Int("days", len(days)).Msg("daily numbers sent")
	}
}

func (n *Numbers) owed(ctx context.Context) ([]time.Time, error) {
	rows, err := n.db.Query(ctx, `
		SELECT d::date FROM generate_series(
			GREATEST((SELECT min(created_at AT TIME ZONE 'UTC')::date FROM users), $1::date - $2::int),
			$1::date - 1, interval '1 day') d
		WHERE NOT EXISTS (SELECT 1 FROM numbers_sent s WHERE s.day = d::date) ORDER BY d`,
		n.now().UTC().Format(time.DateOnly), backfill)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[time.Time])
}

func (n *Numbers) sendDay(ctx context.Context, d time.Time) error {
	metrics, err := n.Of(ctx, d)
	if err != nil {
		return err
	}
	body, err := json.Marshal(map[string]any{"day": d.Format(time.DateOnly), "metrics": metrics})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, n.url, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-App-Key", n.key)
	res, err := n.http.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode/100 != 2 {
		var said struct {
			Error struct {
				Code string `json:"code"`
			} `json:"error"`
		}
		_ = json.NewDecoder(io.LimitReader(res.Body, 4096)).Decode(&said)
		return fmt.Errorf("staffroom answered %d %s", res.StatusCode, said.Error.Code)
	}
	_, err = n.db.Exec(ctx, `INSERT INTO numbers_sent (day) VALUES ($1) ON CONFLICT (day) DO UPDATE SET sent_at = now()`, d)
	return err
}

// Of counts the day that starts at d (UTC midnight), as things stood when it
// ended.
func (n *Numbers) Of(ctx context.Context, d time.Time) ([]Metric, error) {
	d = d.UTC()
	end := d.AddDate(0, 0, 1)
	all, err := (&reader{db: n.db, asOf: end, own: n.own}).read(ctx)
	if err != nil {
		return nil, err
	}
	m := &tally{today: int32(d.Unix() / 86400)}

	is := map[Is]int{}
	people := map[uuid.UUID]*Signals{}
	guests := 0
	for _, s := range all {
		v := Judge(s, end).Is
		is[v]++
		if v == Ours || v == Test || v == Spam {
			continue
		}
		people[s.ID] = s
		if s.Guest {
			guests++
		}
	}
	m.count("People", "people_real", "Real", is[Real])
	m.count("People", "people_trying", "Trying it out", is[Trying])
	m.count("People", "people_early", "Too early to tell", is[Early])
	m.count("People", "people_quiet", "Gone quiet", is[Quiet])
	m.count("People", "people_spam", "Likely spam", is[Spam])
	m.count("People", "people_ours", "Ours and tests", is[Ours]+is[Test])
	m.count("People", "accounts", "With an account", len(people)-guests)
	m.count("People", "guests", "Guests", guests)

	m.people(people)
	if err := n.homes(ctx, m, people, end); err != nil {
		return nil, err
	}
	m.phones(people)
	if err := n.happened(ctx, m, d); err != nil {
		return nil, err
	}
	var stored int64
	paying := 0
	for _, s := range all {
		stored += s.StorageBytes
		if s.Paying {
			paying++
		}
	}
	m.add("Running it", "paying", "People paying", "count", int64(paying))
	m.add("Running it", "storage", "Photos and files stored", "bytes", stored)
	return m.out, nil
}

type tally struct {
	today int32 // days since 1970
	out   []Metric
}

func (m *tally) add(group, name, label, unit string, value int64) {
	m.out = append(m.out, Metric{Name: name, Label: label, Group: group, Unit: unit, Value: value})
}

func (m *tally) count(group, name, label string, n int) { m.add(group, name, label, "count", int64(n)) }

// share adds a percentage of those who started between from and to days ago,
// or nothing where they were too few to speak of.
func (m *tally) share(group, name, label string, people map[uuid.UUID]*Signals, from, to int32, did func(s *Signals, start int32) bool) {
	of, yes := 0, 0
	for _, s := range people {
		start := int32(s.Created.Unix() / 86400)
		if ago := m.today - start; ago < from || ago > to {
			continue
		}
		of++
		if did(s, start) {
			yes++
		}
	}
	if of >= enough {
		m.add(group, name, label, "percent", int64((yes*100+of/2)/of))
	}
}

func seenBetween(s *Signals, from, to int32) bool {
	for _, d := range s.SeenOn {
		if d >= from && d <= to {
			return true
		}
	}
	return false
}

func (m *tally) people(people map[uuid.UUID]*Signals) {
	var google, apple, email, guests, became, onDay, inWeek, inMonth int
	for _, s := range people {
		if int32(s.Created.Unix()/86400) == m.today {
			switch {
			case s.Guest || !s.BecameOn.IsZero():
				guests++
			case s.Google:
				google++
			case s.Apple:
				apple++
			default:
				email++
			}
		}
		if !s.BecameOn.IsZero() && int32(s.BecameOn.Unix()/86400) == m.today {
			became++
		}
		switch {
		case seenBetween(s, m.today, m.today):
			onDay++
			fallthrough
		case seenBetween(s, m.today-6, m.today):
			inWeek++
			fallthrough
		case seenBetween(s, m.today-29, m.today):
			inMonth++
		}
	}
	m.count("New that day", "new_google", "With Google", google)
	m.count("New that day", "new_apple", "With Apple", apple)
	m.count("New that day", "new_email", "With an email address", email)
	m.count("New that day", "new_guests", "As a guest", guests)
	m.count("New that day", "guests_upgraded", "Guests who made an account", became)

	m.count("Using it", "active_day", "That day", onDay)
	m.count("Using it", "active_week", "In the last 7 days", inWeek)
	m.count("Using it", "active_month", "In the last 30 days", inMonth)

	const first = "First days, of newcomers"
	m.share(first, "first_item", "Added something within a day", people, 1, 14, func(s *Signals, _ int32) bool {
		return !s.FirstItem.IsZero() && s.FirstItem.Sub(s.Created) < day
	})
	m.share(first, "with_others", "Live with someone after a week", people, 7, 27, func(s *Signals, _ int32) bool {
		return s.LargestHome > 1
	})
	m.share(first, "back_next_day", "Came back the next day", people, 1, 30, func(s *Signals, start int32) bool {
		return seenBetween(s, start+1, start+1)
	})
	m.share(first, "back_week", "Came back a week later", people, 13, 42, func(s *Signals, start int32) bool {
		return seenBetween(s, start+7, start+13)
	})
	m.share(first, "back_month", "Came back a month later", people, 36, 65, func(s *Signals, start int32) bool {
		return seenBetween(s, start+30, start+36)
	})
}

// homes counts households and what brings people into them. A household is
// counted when at least one counted person lives in it.
func (n *Numbers) homes(ctx context.Context, m *tally, people map[uuid.UUID]*Signals, end time.Time) error {
	rows, err := n.db.Query(ctx, `
		SELECT array_agg(user_id) FROM group_memberships
		WHERE joined_at < $1 AND (left_at IS NULL OR left_at >= $1) GROUP BY group_id`, end)
	if err != nil {
		return fmt.Errorf("count households: %w", err)
	}
	var members []uuid.UUID
	var alone, shared, used int
	if _, err := pgx.ForEachRow(rows, []any{&members}, func() error {
		counted, here := 0, false
		for _, id := range members {
			if s := people[id]; s != nil {
				counted++
				here = here || seenBetween(s, m.today-6, m.today)
			}
		}
		switch {
		case counted == 0:
			return nil
		case len(members) > 1:
			shared++
		default:
			alone++
		}
		if here {
			used++
		}
		return nil
	}); err != nil {
		return fmt.Errorf("count households: %w", err)
	}
	m.count("Households", "homes_shared", "Two people or more", shared)
	m.count("Households", "homes_alone", "One person", alone)
	m.count("Households", "homes_used", "Used in the last 7 days", used)

	// An invite lasts a week and keeps only its end; one taken back early
	// counts on the wrong day.
	counted := make([]uuid.UUID, 0, len(people))
	for id := range people {
		counted = append(counted, id)
	}
	var invites, joined int
	if err := n.db.QueryRow(ctx, `
		SELECT (SELECT count(*)::int FROM group_invites
				WHERE expires_at >= $1::timestamptz + interval '6 days' AND expires_at < $1::timestamptz + interval '7 days' AND created_by = ANY($2)),
			(SELECT count(*)::int FROM group_memberships m JOIN groups g ON g.id = m.group_id
				WHERE m.joined_at >= $1::timestamptz - interval '1 day' AND m.joined_at < $1 AND m.user_id = ANY($2)
				AND g.created_by IS DISTINCT FROM m.user_id)`, end, counted).Scan(&invites, &joined); err != nil {
		return fmt.Errorf("count invites: %w", err)
	}
	m.count("Households", "invites", "Invites made that day", invites)
	m.count("Households", "joined", "People who moved in that day", joined)
	return nil
}

func (m *tally) phones(people map[uuid.UUID]*Signals) {
	var iphone, android, browser, unknown int
	for _, s := range people {
		if !seenBetween(s, m.today-29, m.today) {
			continue
		}
		if s.IPhone {
			iphone++
		}
		if s.Android {
			android++
		}
		if s.Browser {
			browser++
		}
		if !s.IPhone && !s.Android && !s.Browser {
			unknown++
		}
	}
	const group = "On what, in the last 30 days"
	m.count(group, "on_iphone", "iPhone", iphone)
	m.count(group, "on_android", "Android", android)
	m.count(group, "on_browser", "Browser with notifications", browser)
	m.count(group, "on_unknown", "Not known", unknown)
}

// happened reads what the server counted on the day (daily_counts,
// internal/watch). A server without that table, or a day from before it,
// leaves these numbers out: nothing is known, which is not zero.
func (n *Numbers) happened(ctx context.Context, m *tally, d time.Time) error {
	var there bool
	if err := n.db.QueryRow(ctx, `SELECT to_regclass('daily_counts') IS NOT NULL`).Scan(&there); err != nil {
		return err
	}
	if !there {
		return nil
	}
	if err := n.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM daily_counts WHERE day <= $1)`, d).Scan(&there); err != nil || !there {
		return err
	}
	const group = "Reaching people that day"
	for _, c := range []struct{ name, label, what, outcome string }{
		{"mails_sent", "Emails sent", "email\\_%", "sent"},
		{"mails_failed", "Emails that never went out", "email\\_%", "failed"},
		{"pushes_sent", "Notifications sent", "push", "accepted"},
		{"pushes_failed", "Notifications that failed", "push", "failed"},
		{"signups_begun", "Sign-ups by email begun", "signup", "begun"},
		{"guests_refused", "Guests turned away", "guest\\_%", "refused\\_%"},
	} {
		var sum int
		if err := n.db.QueryRow(ctx, `
			SELECT COALESCE(sum(count), 0)::int FROM daily_counts
			WHERE day = $1 AND what LIKE $2 AND outcome LIKE $3 AND what <> 'guest_upgrade'`, d, c.what, c.outcome).Scan(&sum); err != nil {
			return fmt.Errorf("read daily counts: %w", err)
		}
		m.count(group, c.name, c.label, sum)
	}
	return nil
}
