package people

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// Accounts is what the app itself does for a person; the back office goes
// through the same code, so the consequences are the same.
type Accounts interface {
	DeleteAccount(ctx context.Context, userID uuid.UUID) error
	ResendEmailVerification(ctx context.Context, email, claim, clientIP, language string) error
}

// Sessions ends sign-ins.
type Sessions interface {
	RevokeUserSessions(userID uuid.UUID) error
}

// Limiter counts attempts in the database, so that both servers count
// together (AuthRepository.ReserveLoginAttempt).
type Limiter interface {
	ReserveLoginAttempt(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error)
}

// Service answers what the people routes ask.
type Service struct {
	db       repositories.DBTX
	accounts Accounts
	sessions Sessions
	limits   Limiter
	secret   string
	mail     bool
	now      func() time.Time
	boards   *boards
}

// ---- limits ----

const (
	pageSize = 25
	// deepest is how many pages of one listing can be turned. Past it the
	// answer is to narrow the search, not to copy the list.
	deepest = 20
)

type budget struct {
	name   string
	limit  int
	window time.Duration
}

// What one person in Staffroom may ask for.
var (
	askBudget    = budget{"ask", 90, time.Minute}
	listBudget   = budget{"list", 400, day}
	personBudget = budget{"person", 200, day}
	labelBudget  = budget{"label", 100, time.Hour}
)

func (s *Service) spend(ctx context.Context, b budget, on string) error {
	ok, err := s.limits.ReserveLoginAttempt(ctx, "people:"+b.name+":"+on, b.limit, b.window)
	if err != nil {
		return err
	}
	if !ok {
		return api.ErrTooManyRequests
	}
	return nil
}

// ---- the log ----

const (
	minWhy, maxWhy = 3, 300
	maxNote        = 500
)

func (s *Service) note(ctx context.Context, action string, person *uuid.UUID, why, outcome string) (int64, error) {
	var id int64
	err := s.db.QueryRow(ctx, `
		INSERT INTO people_log (asker, action, person_id, why, outcome) VALUES ($1, $2, $3, $4, $5) RETURNING id`,
		askerOf(ctx), action, person, why, outcome).Scan(&id)
	if err != nil {
		return 0, fmt.Errorf("write down who asked: %w", err)
	}
	return id, nil
}

func cleanWhy(why string) (string, error) {
	why = strings.TrimSpace(why)
	if n := utf8.RuneCountInString(why); n < minWhy || n > maxWhy {
		return "", &api.ValidationError{Field: "why", Message: fmt.Sprintf("say why, in %d to %d characters", minWhy, maxWhy)}
	}
	return why, nil
}

// LogLine is one entry about one person.
type LogLine struct {
	At      time.Time `json:"at"`
	Asker   string    `json:"asker"`
	Action  string    `json:"action"`
	Why     string    `json:"why,omitempty"`
	Outcome string    `json:"outcome,omitempty"`
}

// ---- overview ----

// Overview is how many people there are, of which kind.
type Overview struct {
	AsOf     time.Time  `json:"as_of"`
	All      int        `json:"all"`
	Accounts int        `json:"accounts"`
	Guests   int        `json:"guests"`
	Waiting  int        `json:"waiting"`
	Off      int        `json:"off"`
	Is       map[Is]int `json:"is"`
	// Started in the last seven days, by verdict.
	NewWeek map[Is]int `json:"new_week"`
}

// Overview counts everybody. Nobody is named, so nothing is written down.
func (s *Service) Overview(ctx context.Context) (*Overview, error) {
	b, labels, err := s.look(ctx)
	if err != nil {
		return nil, err
	}
	o := &Overview{AsOf: b.at, Is: map[Is]int{}, NewWeek: map[Is]int{}}
	for _, is := range Verdicts {
		o.Is[is], o.NewWeek[is] = 0, 0
	}
	for _, c := range b.cards {
		is, _, _ := c.is(labels)
		o.All++
		o.Is[is]++
		if c.Guest {
			o.Guests++
		} else {
			o.Accounts++
		}
		if c.Off() {
			o.Off++
		}
		if b.at.Sub(c.Created) < 7*day {
			o.NewWeek[is]++
		}
	}
	return o, s.db.QueryRow(ctx, "SELECT count(*)::int FROM ("+waitingSQL+") w").Scan(&o.Waiting)
}

func (s *Service) look(ctx context.Context) (*board, map[uuid.UUID]Is, error) {
	b, err := s.boards.get(ctx)
	if err != nil {
		return nil, nil, err
	}
	labels, err := s.boards.labels(ctx)
	return b, labels, err
}

// ---- list ----

// Kinds of people.
const (
	KindAccount = "account"
	KindGuest   = "guest"
	// KindWaiting is a sign-up whose emailed code was never entered: an
	// address and a date, no account.
	KindWaiting = "waiting"
)

// Ask is a listing's filters. Empty ones do not filter.
type Ask struct {
	Kind     string `json:"kind"`
	Is       []Is   `json:"is"`
	SignIn   string `json:"signin"`   // google, apple, email
	Platform string `json:"platform"` // iphone, android, browser, unknown
	Home     string `json:"home"`     // none, alone, shared
	Seen     string `json:"seen"`     // week, month, longer
	Started  string `json:"started"`  // week, month
	State    string `json:"state"`    // off, asleep
	Paying   bool   `json:"paying"`
	Search   string `json:"search"` // part of an address
	Sort     string `json:"sort"`   // newest (default), seen, days
	Page     int    `json:"page"`   // from 0
}

// Row is one person in a listing.
type Row struct {
	ID       uuid.UUID  `json:"id"`
	Kind     string     `json:"kind"`
	Email    string     `json:"email,omitempty"`
	SignIn   []string   `json:"signin"`
	State    string     `json:"state"`
	Is       Is         `json:"is,omitempty"`
	Sure     string     `json:"sure,omitempty"`
	ByHand   bool       `json:"by_hand"`
	Created  time.Time  `json:"created_at"`
	LastSeen *time.Time `json:"last_seen_at,omitempty"`
	DaysSeen int        `json:"days_seen"`
	Home     int        `json:"home"` // people in their largest household, themselves included
	Paying   bool       `json:"paying"`
}

// Listing is one page.
type Listing struct {
	AsOf  time.Time `json:"as_of"`
	Total int       `json:"total"`
	Page  int       `json:"page"`
	Size  int       `json:"size"`
	// More says a next page can be asked for; Cut that there would be one,
	// but the listing goes no deeper.
	More bool  `json:"more"`
	Cut  bool  `json:"cut"`
	Rows []Row `json:"rows"`
}

const minSearch, maxSearch = 3, 100

func oneOf(field, value string, allowed ...string) error {
	if value == "" || slices.Contains(allowed, value) {
		return nil
	}
	return &api.ValidationError{Field: field, Message: "unknown value"}
}

func (a *Ask) validate() error {
	a.Search = strings.TrimSpace(a.Search)
	if n := utf8.RuneCountInString(a.Search); n > 0 && (n < minSearch || n > maxSearch) {
		return &api.ValidationError{Field: "search", Message: fmt.Sprintf("search for %d characters or more", minSearch)}
	}
	if a.Page < 0 || a.Page >= deepest {
		return &api.ValidationError{Field: "page", Message: "the list goes no further; narrow it down"}
	}
	for _, is := range a.Is {
		if !slices.Contains(Verdicts, is) {
			return &api.ValidationError{Field: "is", Message: "unknown value"}
		}
	}
	return errors.Join(
		oneOf("kind", a.Kind, KindAccount, KindGuest, KindWaiting),
		oneOf("signin", a.SignIn, "google", "apple", "email"),
		oneOf("platform", a.Platform, "iphone", "android", "browser", "unknown"),
		oneOf("home", a.Home, "none", "alone", "shared"),
		oneOf("seen", a.Seen, "week", "month", "longer"),
		oneOf("started", a.Started, "week", "month"),
		oneOf("state", a.State, "off", "asleep"),
		oneOf("sort", a.Sort, "newest", "seen", "days"),
	)
}

func (a *Ask) matches(c *card, is Is, now time.Time) bool {
	seen, started := now.Sub(c.LastSeen), now.Sub(c.Created)
	return (a.Kind == "" || a.Kind == kindOf(c.Signals)) &&
		(len(a.Is) == 0 || slices.Contains(a.Is, is)) &&
		(a.SignIn == "" || slices.Contains(signIns(c.Signals), a.SignIn)) &&
		pick(a.Platform, map[string]bool{"iphone": c.IPhone, "android": c.Android, "browser": c.Browser,
			"unknown": !c.IPhone && !c.Android && !c.Browser}) &&
		pick(a.Home, map[string]bool{"none": c.LargestHome == 0, "alone": c.LargestHome == 1, "shared": c.LargestHome > 1}) &&
		pick(a.Seen, map[string]bool{"week": seen < 7*day, "month": seen < 30*day, "longer": seen >= 30*day}) &&
		pick(a.Started, map[string]bool{"week": started < 7*day, "month": started < 30*day}) &&
		(a.State == "" || a.State == stateOf(c.Signals)) &&
		(!a.Paying || c.Paying)
}

func pick(want string, has map[string]bool) bool { return want == "" || has[want] }

func kindOf(s *Signals) string {
	if s.Guest {
		return KindGuest
	}
	return KindAccount
}

func stateOf(s *Signals) string {
	switch {
	case s.Active:
		return "on"
	case s.Locked:
		return "asleep"
	default:
		return "off"
	}
}

func signIns(s *Signals) []string {
	out := []string{}
	if s.Google {
		out = append(out, "google")
	}
	if s.Apple {
		out = append(out, "apple")
	}
	if s.Password {
		out = append(out, "email")
	}
	return out
}

// List answers one page of people.
func (s *Service) List(ctx context.Context, a Ask) (*Listing, error) {
	if err := a.validate(); err != nil {
		return nil, err
	}
	if err := s.spend(ctx, listBudget, askerOf(ctx)); err != nil {
		return nil, err
	}
	l, err := s.list(ctx, a)
	if err != nil {
		return nil, err
	}
	what := "page " + strconv.Itoa(a.Page+1)
	if a.Search != "" {
		what = "searched by address, " + what
	}
	_, err = s.note(ctx, "list", nil, "", fmt.Sprintf("%s: %d of %d people", what, len(l.Rows), l.Total))
	return l, err
}

func (s *Service) list(ctx context.Context, a Ask) (*Listing, error) {
	if a.Kind == KindWaiting {
		return s.listWaiting(ctx, a)
	}
	b, labels, err := s.look(ctx)
	if err != nil {
		return nil, err
	}
	var found map[uuid.UUID]bool
	if a.Search != "" {
		if found, err = s.search(ctx, a.Search); err != nil {
			return nil, err
		}
	}
	var hits []card
	for _, c := range b.cards {
		is, _, _ := c.is(labels)
		if (found == nil || found[c.ID]) && a.matches(&c, is, b.at) {
			hits = append(hits, c)
		}
	}
	switch a.Sort {
	case "seen":
		slices.SortStableFunc(hits, func(x, y card) int { return y.LastSeen.Compare(x.LastSeen) })
	case "days":
		slices.SortStableFunc(hits, func(x, y card) int { return y.DaysSeen - x.DaysSeen })
	}
	l := page(a, b.at, len(hits))
	from := min(a.Page*pageSize, len(hits))
	hits = hits[from:min(from+pageSize, len(hits))]

	// Addresses are read for the rows shown and no others, and with them
	// whether the account is still there.
	ids := make([]uuid.UUID, len(hits))
	for i, c := range hits {
		ids[i] = c.ID
	}
	type now struct {
		email          string
		active, asleep bool
	}
	present := map[uuid.UUID]now{}
	rows, err := s.db.Query(ctx, `
		SELECT id, CASE WHEN is_guest THEN '' ELSE email END, is_active, guest_locked_at IS NOT NULL
		FROM users WHERE id = ANY($1) AND deleted_at IS NULL`, ids)
	if err != nil {
		return nil, err
	}
	var id uuid.UUID
	var n now
	if _, err = pgx.ForEachRow(rows, []any{&id, &n.email, &n.active, &n.asleep}, func() error {
		present[id] = n
		return nil
	}); err != nil {
		return nil, err
	}
	for _, c := range hits {
		n, ok := present[c.ID]
		if !ok {
			continue
		}
		is, sure, byHand := c.is(labels)
		seen := c.LastSeen
		l.Rows = append(l.Rows, Row{
			ID: c.ID, Kind: kindOf(c.Signals), Email: n.email, SignIn: signIns(c.Signals),
			State: stateOf(&Signals{Active: n.active, Locked: n.asleep}), Is: is, Sure: sure, ByHand: byHand,
			Created: c.Created, LastSeen: &seen, DaysSeen: c.DaysSeen, Home: c.LargestHome, Paying: c.Paying,
		})
	}
	return l, nil
}

func page(a Ask, asOf time.Time, total int) *Listing {
	next := (a.Page+1)*pageSize < total
	return &Listing{
		AsOf: asOf, Total: total, Page: a.Page, Size: pageSize, Rows: []Row{},
		More: next && a.Page+1 < deepest, Cut: next && a.Page+1 == deepest,
	}
}

var likeEscaper = strings.NewReplacer(`\`, `\\`, "%", `\%`, "_", `\_`)

func (s *Service) search(ctx context.Context, part string) (map[uuid.UUID]bool, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id FROM users WHERE deleted_at IS NULL AND NOT is_guest AND email ILIKE '%' || $1 || '%'`, likeEscaper.Replace(part))
	if err != nil {
		return nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	found := make(map[uuid.UUID]bool, len(ids))
	for _, id := range ids {
		found[id] = true
	}
	return found, err
}

// waitingSQL are the sign-ups that still wait for their code, the newest of
// each address, where no account has it by now. A guest who gave an address
// is in the list as a guest.
const waitingSQL = `
	SELECT DISTINCT ON (t.email) t.id, t.email, t.created_at, t.expires_at FROM email_verification_tokens t
	WHERE t.used_at IS NULL AND t.user_id IS NULL
	AND NOT EXISTS (SELECT 1 FROM users u WHERE u.email = t.email AND u.is_verified AND u.deleted_at IS NULL)
	ORDER BY t.email, t.created_at DESC`

func (s *Service) listWaiting(ctx context.Context, a Ask) (*Listing, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id, email, created_at, count(*) OVER ()::int FROM (`+waitingSQL+`) w
		WHERE $1 = '' OR email ILIKE '%' || $1 || '%'
		ORDER BY created_at DESC, id LIMIT $2 OFFSET $3`, likeEscaper.Replace(a.Search), pageSize, a.Page*pageSize)
	if err != nil {
		return nil, err
	}
	total := 0
	var out []Row
	r := Row{Kind: KindWaiting, SignIn: []string{"email"}, State: KindWaiting}
	if _, err = pgx.ForEachRow(rows, []any{&r.ID, &r.Email, &r.Created, &total}, func() error {
		out = append(out, r)
		return nil
	}); err != nil {
		return nil, err
	}
	l := page(a, s.now(), total)
	l.Rows = append(l.Rows, out...)
	return l, nil
}

// ---- one person ----

// Count is how many of one thing somebody added or did.
type Count struct {
	What string `json:"what"`
	N    int    `json:"n"`
}

// Label is what a person of the team said.
type Label struct {
	Is    Is        `json:"is"`
	Note  string    `json:"note"`
	SetBy string    `json:"set_by"`
	SetAt time.Time `json:"set_at"`
}

// Reach is whether mail and notifications get to somebody.
type Reach struct {
	// Tips: they left the tips by email on.
	Tips bool `json:"tips"`
	// The newest mail of the tips and check-ins that went out, and the newest
	// that did not, since other mails are not written down per person.
	MailSent   *time.Time `json:"mail_sent_at,omitempty"`
	MailFailed *time.Time `json:"mail_failed_at,omitempty"`
	// Devices that can be sent notifications.
	Phones   int `json:"phones"`
	Browsers int `json:"browsers"`
}

// Waiting is an address that still waits for its code.
type Waiting struct {
	Email   string    `json:"email"`
	Since   time.Time `json:"since"`
	Expires time.Time `json:"expires_at"`

	claim uuid.UUID
}

// Person is everything the back office may see of somebody.
type Person struct {
	Row
	Verdict       *Verdict   `json:"verdict,omitempty"`
	Label         *Label     `json:"label,omitempty"`
	Confirmed     bool       `json:"confirmed"`
	BecameAccount *time.Time `json:"became_account_at,omitempty"`
	Language      string     `json:"language,omitempty"`
	TimeZone      string     `json:"time_zone,omitempty"`
	Platforms     []string   `json:"platforms"`
	Homes         []int      `json:"homes"` // people in each household, the largest first
	Counts        []Count    `json:"counts"`
	Files         int        `json:"files"`
	StorageBytes  int64      `json:"storage_bytes"`
	Invites       int        `json:"invites"`
	Reach         *Reach     `json:"reach,omitempty"`
	Waiting       *Waiting   `json:"waiting,omitempty"`
	Log           []LogLine  `json:"log"`
	Can           []Action   `json:"can"`
}

var errNoPerson = &api.NotFoundError{Resource: "person"}

// Person answers one person's page and writes down who looked and why.
func (s *Service) Person(ctx context.Context, id uuid.UUID, why string) (*Person, error) {
	why, err := cleanWhy(why)
	if err != nil {
		return nil, err
	}
	if err := s.spend(ctx, personBudget, askerOf(ctx)); err != nil {
		return nil, err
	}
	p, err := s.person(ctx, id)
	if err != nil {
		return nil, err
	}
	if _, err := s.note(ctx, "look", &id, why, ""); err != nil {
		return nil, err
	}
	p.Log, err = s.logOf(ctx, id)
	return p, err
}

func (s *Service) person(ctx context.Context, id uuid.UUID) (*Person, error) {
	asOf := s.now()
	found, err := (&reader{db: s.db, asOf: asOf, own: s.boards.own, ids: []uuid.UUID{id}}).read(ctx)
	if err != nil {
		return nil, err
	}
	if len(found) == 0 {
		return s.waitingPerson(ctx, id)
	}
	sig := found[0]
	v := Judge(sig, asOf)
	seen := sig.LastSeen
	p := &Person{
		Row: Row{
			ID: id, Kind: kindOf(sig), SignIn: signIns(sig), State: stateOf(sig), Is: v.Is, Sure: v.Sure, ByHand: v.ByHand,
			Created: sig.Created, LastSeen: &seen, DaysSeen: sig.DaysSeen, Home: sig.LargestHome, Paying: sig.Paying,
		},
		Verdict: &v, Confirmed: sig.Confirmed && !sig.Guest, Language: sig.Language, TimeZone: sig.TimeZone,
		Platforms: []string{}, Homes: append([]int{}, sig.Homes...), Files: sig.Files, StorageBytes: sig.StorageBytes, Invites: sig.Invites,
		Reach: &Reach{},
	}
	if !sig.BecameOn.IsZero() {
		p.BecameAccount = &sig.BecameOn
	}
	for name, has := range map[string]bool{"iphone": sig.IPhone, "android": sig.Android, "browser": sig.Browser} {
		if has {
			p.Platforms = append(p.Platforms, name)
		}
	}
	slices.Sort(p.Platforms)

	p.Counts = []Count{{"items", sig.Items}}
	for _, d := range deeds {
		var n int
		if err := s.db.QueryRow(ctx, fmt.Sprintf("SELECT count(*)::int FROM %s WHERE %s = $1", d.Table, d.Who), id).Scan(&n); err != nil {
			return nil, fmt.Errorf("count %s: %w", d.Key, err)
		}
		p.Counts = append(p.Counts, Count{d.Key, n})
	}

	var label Label
	if err := s.db.QueryRow(ctx, `
		SELECT CASE WHEN u.is_guest THEN '' ELSE u.email END, u.tips_emails_enabled AND NOT u.is_guest,
			(SELECT max(sent_at) FROM (SELECT sent_at FROM onboarding_email_sends WHERE user_id = u.id
				UNION ALL SELECT sent_at FROM reengagement_email_sends WHERE user_id = u.id) m),
			(SELECT max(attempted_at) FROM (SELECT attempted_at FROM onboarding_email_sends WHERE user_id = u.id AND sent_at IS NULL AND failed_attempts > 0
				UNION ALL SELECT attempted_at FROM reengagement_email_sends WHERE user_id = u.id AND sent_at IS NULL AND last_error IS NOT NULL) m),
			(SELECT count(*)::int FROM device_tokens WHERE user_id = u.id),
			(SELECT count(*)::int FROM push_subscriptions WHERE user_id = u.id),
			COALESCE(l.label, ''), COALESCE(l.note, ''), COALESCE(l.set_by, ''), COALESCE(l.set_at, u.created_at)
		FROM users u LEFT JOIN people_labels l ON l.user_id = u.id WHERE u.id = $1`, id).Scan(
		&p.Email, &p.Reach.Tips, &p.Reach.MailSent, &p.Reach.MailFailed, &p.Reach.Phones, &p.Reach.Browsers,
		&label.Is, &label.Note, &label.SetBy, &label.SetAt); err != nil {
		return nil, fmt.Errorf("read person: %w", err)
	}
	if label.Is != "" {
		p.Label = &label
	}
	if sig.Guest {
		if p.Waiting, err = s.waitingClaim(ctx, "t.user_id = $1", id); err != nil {
			return nil, err
		}
	}
	p.Can = s.can(p)
	return p, nil
}

func (s *Service) waitingClaim(ctx context.Context, where string, id uuid.UUID) (*Waiting, error) {
	var w Waiting
	err := s.db.QueryRow(ctx, `
		SELECT t.id, t.email, t.created_at, t.expires_at FROM email_verification_tokens t
		WHERE t.used_at IS NULL AND `+where+`
		AND NOT EXISTS (SELECT 1 FROM users u WHERE u.email = t.email AND u.is_verified AND u.deleted_at IS NULL)
		ORDER BY t.created_at DESC LIMIT 1`, id).Scan(&w.claim, &w.Email, &w.Since, &w.Expires)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	return &w, err
}

func (s *Service) waitingPerson(ctx context.Context, id uuid.UUID) (*Person, error) {
	w, err := s.waitingClaim(ctx, "t.user_id IS NULL AND t.id = $1", id)
	if err != nil {
		return nil, err
	}
	if w == nil {
		return nil, errNoPerson
	}
	p := &Person{
		Row:       Row{ID: id, Kind: KindWaiting, Email: w.Email, SignIn: []string{"email"}, State: KindWaiting, Created: w.Since},
		Platforms: []string{}, Homes: []int{}, Counts: []Count{}, Waiting: w,
	}
	p.Can = s.can(p)
	return p, nil
}

func (s *Service) logOf(ctx context.Context, id uuid.UUID) ([]LogLine, error) {
	rows, err := s.db.Query(ctx, `
		SELECT at, asker, action, why, outcome FROM people_log WHERE person_id = $1 ORDER BY at DESC, id DESC LIMIT 20`, id)
	if err != nil {
		return nil, err
	}
	lines, err := pgx.CollectRows(rows, pgx.RowToStructByPos[LogLine])
	if lines == nil {
		lines = []LogLine{}
	}
	return lines, err
}

// SetLabel says by hand what somebody is; an empty label takes it back.
func (s *Service) SetLabel(ctx context.Context, id uuid.UUID, is Is, note string) error {
	note = strings.TrimSpace(note)
	if utf8.RuneCountInString(note) > maxNote {
		return &api.ValidationError{Field: "note", Message: fmt.Sprintf("a note has at most %d characters", maxNote)}
	}
	if is != "" && !slices.Contains([]Is{Real, Test, Spam, Ours}, is) {
		return &api.ValidationError{Field: "is", Message: "a label is real, test, spam or ours"}
	}
	if err := s.spend(ctx, labelBudget, askerOf(ctx)); err != nil {
		return err
	}
	var there bool
	if err := s.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM users WHERE id = $1 AND deleted_at IS NULL)`, id).Scan(&there); err != nil {
		return err
	}
	if !there {
		return errNoPerson
	}
	if is == "" {
		if _, err := s.note(ctx, "label", &id, "", "label taken back"); err != nil {
			return err
		}
		_, err := s.db.Exec(ctx, `DELETE FROM people_labels WHERE user_id = $1`, id)
		return err
	}
	if _, err := s.note(ctx, "label", &id, "", "labelled "+string(is)); err != nil {
		return err
	}
	_, err := s.db.Exec(ctx, `
		INSERT INTO people_labels (user_id, label, note, set_by) VALUES ($1, $2, $3, $4)
		ON CONFLICT (user_id) DO UPDATE SET label = EXCLUDED.label, note = EXCLUDED.note, set_by = EXCLUDED.set_by, set_at = now()`,
		id, is, note, askerOf(ctx))
	return err
}

// ---- asking twice ----

const confirmFor = 5 * time.Minute

// confirmation is what the first ask answers with and the second must bring:
// good for five minutes, for the same person asking the same thing.
func (s *Service) confirmation(asker string, action Action, id uuid.UUID, until int64) string {
	mac := hmac.New(sha256.New, []byte(s.secret))
	fmt.Fprintf(mac, "people confirm|%s|%s|%s|%d", asker, action, id, until)
	return strconv.FormatInt(until, 10) + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

func (s *Service) confirmed(asker string, action Action, id uuid.UUID, token string) bool {
	at, _, _ := strings.Cut(token, ".")
	until, err := strconv.ParseInt(at, 10, 64)
	return err == nil && s.now().Unix() <= until && hmac.Equal([]byte(token), []byte(s.confirmation(asker, action, id, until)))
}
