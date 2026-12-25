package services

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/testdb"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// postbox is a mail provider that can refuse, hang, and be asked what
// arrived.
type postbox struct {
	mu    sync.Mutex
	fails error
	hangs time.Duration
	tries int
	got   []postcard
}

type postcard struct{ to, subject, text string }

func (p *postbox) Send(to, subject, text string, _ bool) error {
	return p.SendHTML(to, subject, "", text)
}

func (p *postbox) SendHTML(to, subject, _, text string) error {
	p.mu.Lock()
	p.tries++
	hangs := p.hangs
	p.mu.Unlock()
	time.Sleep(hangs)
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.fails != nil {
		return p.fails
	}
	p.got = append(p.got, postcard{to, subject, text})
	return nil
}

func (p *postbox) set(err error) { p.mu.Lock(); defer p.mu.Unlock(); p.fails = err }

func (p *postbox) all() []postcard {
	p.mu.Lock()
	defer p.mu.Unlock()
	return append([]postcard(nil), p.got...)
}

func (p *postbox) tried() int { p.mu.Lock(); defer p.mu.Unlock(); return p.tries }

var codeIn = regexp.MustCompile("code is: ([A-Z2-9]{8})")

func (c postcard) code(t *testing.T) string {
	t.Helper()
	m := codeIn.FindStringSubmatch(c.text)
	require.Len(t, m, 2, "no code in %q", c.text)
	return m[1]
}

var errRefused = watch.As(watch.Credentials, errors.New("403 UnrecognizedClientException"))

type letterWorld struct {
	t    *testing.T
	db   *pgxpool.Pool
	box  *postbox
	down bool
}

func newLetterWorld(t *testing.T) *letterWorld {
	return &letterWorld{t: t, db: testdb.New(t), box: &postbox{}}
}

// server is one more server on the same database.
func (w *letterWorld) server() *Letters {
	l := NewLetters(repositories.NewLetterRepository(w.db), repositories.NewUserRepository(w.db), w.box, "one secret for both", "https://app.example")
	l.SetDown(func() bool { return w.down })
	return l
}

// pass lets time go by for the database, whose clock is the one that counts.
func (w *letterWorld) pass(d time.Duration) {
	w.t.Helper()
	for table, columns := range map[string][]string{
		"letters":                   {"created_at", "due_at", "useful_until", "code_at", "leased_until", "done_at"},
		"email_verification_tokens": {"expires_at", "created_at"},
		"password_reset_tokens":     {"expires_at"},
	} {
		sets := make([]string, len(columns))
		for i, c := range columns {
			sets[i] = fmt.Sprintf("%[1]s = %[1]s - make_interval(secs => %[2]f)", c, d.Seconds())
		}
		_, err := w.db.Exec(context.Background(), "UPDATE "+table+" SET "+strings.Join(sets, ", "))
		require.NoError(w.t, err)
	}
}

func (w *letterWorld) signUp(l *Letters, email string) uuid.UUID {
	w.t.Helper()
	claim := &models.EmailClaim{ID: uuid.New(), Email: email, PasswordHash: "a hash", FirstName: "Ann"}
	require.NoError(w.t, l.SignUp(context.Background(), claim, true, "en"))
	return claim.ID
}

// works reports whether a code makes an account now.
func (w *letterWorld) works(code string) bool {
	w.t.Helper()
	var ok bool
	require.NoError(w.t, w.db.QueryRow(context.Background(),
		"SELECT EXISTS (SELECT 1 FROM email_verification_tokens WHERE token_hash = $1 AND expires_at > now() AND used_at IS NULL)",
		resetTokenHash(code)).Scan(&ok))
	return ok
}

func (w *letterWorld) resetWorks(code string) bool {
	w.t.Helper()
	var ok bool
	require.NoError(w.t, w.db.QueryRow(context.Background(),
		"SELECT EXISTS (SELECT 1 FROM password_reset_tokens WHERE token_hash = $1 AND expires_at > now() AND used_at IS NULL)",
		resetTokenHash(code)).Scan(&ok))
	return ok
}

func (w *letterWorld) states() map[string]int {
	w.t.Helper()
	rows, err := w.db.Query(context.Background(), "SELECT state || CASE WHEN trouble = '' THEN '' ELSE ':' || trouble END, count(*) FROM letters GROUP BY 1")
	require.NoError(w.t, err)
	defer rows.Close()
	out := map[string]int{}
	for rows.Next() {
		var s string
		var n int
		require.NoError(w.t, rows.Scan(&s, &n))
		out[s] = n
	}
	return out
}

func (w *letterWorld) user(email, language string) uuid.UUID {
	w.t.Helper()
	id := uuid.New()
	_, err := w.db.Exec(context.Background(), "INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, language) VALUES ($1, $2, 'x', 'Ann', '', TRUE, TRUE, $3)", id, email, language)
	require.NoError(w.t, err)
	return id
}

// The code of a sign-up is mailed, works, and is nowhere in the database;
// neither are the address and password hash once the claim holds them.
func TestLetters_SignUpCodeWorksAndIsStoredNowhere(t *testing.T) {
	w := newLetterWorld(t)
	l := w.server()
	w.signUp(l, "ann@example.com")
	l.Deliver(context.Background())

	got := w.box.all()
	require.Len(t, got, 1)
	assert.Equal(t, "ann@example.com", got[0].to)
	code := got[0].code(t)
	assert.True(t, w.works(code))
	assert.NotContains(t, got[0].text, "Sorry")

	var letters, claims string
	require.NoError(t, w.db.QueryRow(context.Background(), "SELECT string_agg(l::text, '') FROM letters l").Scan(&letters))
	require.NoError(t, w.db.QueryRow(context.Background(), "SELECT string_agg(l::text, '') FROM email_verification_tokens l").Scan(&claims))
	assert.NotContains(t, letters+claims, code)
	assert.NotContains(t, letters, "ann@example.com")
	assert.NotContains(t, letters, "a hash")
	assert.Equal(t, map[string]int{"sent": 1}, w.states())
}

// An address that has an account costs the same row and gets nothing.
func TestLetters_UnwantedSignUpLooksTheSame(t *testing.T) {
	w := newLetterWorld(t)
	l := w.server()
	for _, wanted := range []bool{true, false} {
		claim := &models.EmailClaim{ID: uuid.New(), Email: "ann@example.com", PasswordHash: "a hash", FirstName: "Ann"}
		require.NoError(t, l.SignUp(context.Background(), claim, wanted, "en"))
	}
	var sizes []int
	require.NoError(t, w.db.QueryRow(context.Background(), "SELECT array_agg(DISTINCT length(data::text)) FROM letters").Scan(&sizes))
	assert.Len(t, sizes, 1, "both rows are of one size")
	l.Deliver(context.Background())
	assert.Len(t, w.box.all(), 1)
}

// Amazon refuses the key for days. Who signed up in the last hours before it
// works again gets a code then, a fresh one that works, with a word about the
// wait. Who asked days ago, or for a password reset hours ago, is left alone.
func TestLetters_OutageOfDaysThenRecovery(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	w.user("ben@example.com", "de")
	l := w.server()

	w.signUp(l, "early@example.com") // three days before the key is replaced
	w.box.set(errRefused)
	l.Deliver(ctx)
	require.Equal(t, 1, w.box.tried())
	assert.Equal(t, map[string]int{"waiting:credentials": 1}, w.states())

	// The board knows now; for three days one letter a minute is tried at
	// most, whatever waits.
	w.down = true
	for range 71 {
		w.pass(time.Hour)
		l.Deliver(ctx)
	}
	assert.LessOrEqual(t, w.box.tried(), 3)
	l.sweep(ctx)
	assert.Equal(t, 1, w.states()["dropped:too_late"])

	// The last hours: asked on a server whose board had not noticed yet.
	w.signUp(l, "late@example.com")
	require.NoError(t, l.Reset(ctx, "ben@example.com", "en"))
	w.pass(3 * time.Hour)
	require.NoError(t, l.Reset(ctx, "ben@example.com", "en"))
	w.pass(20 * time.Minute)

	w.box.set(nil)
	w.down = false
	l.Recovered(watch.MailSES)
	w.pass(5 * time.Second)
	l.Deliver(ctx)
	l.sweep(ctx)

	byAddress := map[string]postcard{}
	for _, c := range w.box.all() {
		byAddress[c.to] = c
	}
	require.Len(t, w.box.all(), 2, "one mail each, none for the sign-up of three days ago: %v", w.box.all())
	assert.True(t, w.works(byAddress["late@example.com"].code(t)))
	assert.True(t, strings.HasPrefix(byAddress["late@example.com"].text, authEmailCopies["en"].Late))
	ben := byAddress["ben@example.com"]
	assert.True(t, strings.HasPrefix(ben.text, authEmailCopies["de"].Late), "in the account's language: %s", ben.text)
}

// Tried again within the code's half hour, a letter carries the same code;
// after it, a fresh one, and the old no longer works.
func TestLetters_NeverAStaleCode(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	l := w.server()
	w.signUp(l, "ann@example.com")

	// Mailed, but this server dies before it can note it.
	send := func() string {
		batch, err := l.repo.Take(ctx, 1, true, time.Minute)
		require.NoError(t, err)
		require.Len(t, batch, 1)
		require.NoError(t, l.try(ctx, batch[0]))
		all := w.box.all()
		return all[len(all)-1].code(t)
	}
	first := send()
	w.pass(2 * time.Minute)
	assert.Equal(t, first, send(), "a second copy of one letter carries one code")
	assert.True(t, w.works(first))
	w.pass(31 * time.Minute)
	assert.False(t, w.works(first))
	fresh := send()
	assert.NotEqual(t, first, fresh)
	assert.True(t, w.works(fresh))
	assert.False(t, w.works(first))
}

// The answer went out and the server died before anything was mailed; the
// other server, which shares only the database and the secret, mails it.
func TestLetters_SurviveTheServerThatTookThem(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	died, other := w.server(), w.server()
	claim := w.signUp(died, "ann@example.com")
	require.NoError(t, died.Resend(ctx, claim, "ann@example.com", "en"))

	// It even had taken them on.
	batch, err := died.repo.Take(ctx, 8, true, time.Minute)
	require.NoError(t, err)
	require.Len(t, batch, 2)
	other.Deliver(ctx)
	assert.Empty(t, w.box.all(), "they are someone's for a minute")
	w.pass(61 * time.Second)
	other.Deliver(ctx)
	w.pass(30 * time.Second)
	other.Deliver(ctx)

	got := w.box.all()
	require.NotEmpty(t, got)
	assert.True(t, w.works(got[len(got)-1].code(t)), "the last code mailed works")
	assert.Zero(t, w.states()["waiting"])
}

// Asked again before the sign-up was worked on, in whatever order the two are
// taken: one working code arrives.
func TestLetters_ResendBeforeTheSignUpWasWorkedOn(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	l := w.server()
	claim := w.signUp(l, "ann@example.com")
	_, err := w.db.Exec(ctx, "UPDATE letters SET due_at = now() + interval '10 minutes'")
	require.NoError(t, err)
	require.NoError(t, l.Resend(ctx, claim, "ann@example.com", "en"))
	for range 4 {
		l.Deliver(ctx)
		w.pass(2 * time.Second)
	}
	got := w.box.all()
	require.Len(t, got, 1)
	assert.True(t, w.works(got[0].code(t)))
	assert.Equal(t, map[string]int{"sent": 1, "dropped:not_needed": 1}, w.states())
}

// Two servers work on one queue: every letter goes out once.
func TestLetters_TwoServersSendEachOnce(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	w.box.hangs = 5 * time.Millisecond
	a, b := w.server(), w.server()
	const people = 200
	for i := range people {
		w.signUp(a, fmt.Sprintf("p%d@example.com", i))
	}
	var wg sync.WaitGroup
	for _, l := range []*Letters{a, b, a, b} {
		wg.Go(func() { l.Deliver(ctx) })
	}
	wg.Wait()
	seen := map[string]int{}
	for _, c := range w.box.all() {
		seen[c.to]++
	}
	assert.Len(t, seen, people)
	assert.Len(t, w.box.all(), people)
	assert.Equal(t, map[string]int{"sent": people}, w.states())
}

// A provider that hangs for longer than a lease keeps its letters all the
// same: the other server does not send them too.
func TestLetters_SlowProviderKeepsItsLetters(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	w.box.hangs = 1500 * time.Millisecond
	a, b := w.server(), w.server()
	a.lease, b.lease = 600*time.Millisecond, 600*time.Millisecond
	w.signUp(a, "ann@example.com")
	done := make(chan struct{})
	go func() { a.Deliver(ctx); close(done) }()
	for range 12 {
		time.Sleep(100 * time.Millisecond)
		b.Deliver(ctx)
	}
	<-done
	assert.Equal(t, 1, w.box.tried())
}

// With the queue full, or email down, nobody is promised a code.
func TestLetters_FullQueueIsHonest(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	l := w.server()
	require.NoError(t, l.Ready())
	_, err := w.db.Exec(ctx, "INSERT INTO letters (id, kind, subject_id, useful_until, due_at) SELECT gen_random_uuid(), 'signup', gen_random_uuid(), now() + interval '1 hour', now() + interval '10 minutes' FROM generate_series(1, $1)", letterFull)
	require.NoError(t, err)
	l.sweep(ctx)
	require.ErrorAs(t, l.Ready(), new(*api.EmailDownError))
	w.pass(2 * time.Hour)
	l.sweep(ctx)
	require.NoError(t, l.Ready(), "and takes sign-ups again once it has room")
	w.down = true
	require.ErrorAs(t, l.Ready(), new(*api.EmailDownError))
}

// An address the provider will not take is not tried for hours, and one bad
// address does not hold up the rest.
func TestLetters_BadAddressIsLetGo(t *testing.T) {
	w := newLetterWorld(t)
	l := w.server()
	w.signUp(l, "nobody@invalid")
	w.box.set(watch.As(watch.Recipient, errors.New("no such mailbox")))
	l.Deliver(context.Background())
	assert.Equal(t, map[string]int{"dropped:recipient": 1}, w.states())
}

// A reset finds out about the address where nobody can time it; an address
// without an account gets nothing.
func TestLetters_Reset(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	w.user("ann@example.com", "fr")
	l := w.server()
	require.NoError(t, l.Reset(ctx, "ann@example.com", "en"))
	require.NoError(t, l.Reset(ctx, "nobody@example.com", "en"))
	require.NoError(t, l.Reset(ctx, "ann@example.com", "en"))
	l.Deliver(ctx)
	got := w.box.all()
	require.Len(t, got, 1)
	assert.Contains(t, got[0].text, authEmailCopies["fr"].Reset.TextCode)
	m := regexp.MustCompile("[A-HJ-NP-Z2-9]{8}").FindString(strings.TrimPrefix(got[0].text, authEmailCopies["fr"].Reset.TextCode))
	assert.True(t, w.resetWorks(m), m)
	assert.Equal(t, 1, w.states()["sent"], "asked twice at once, one mail")
	assert.Zero(t, w.states()["waiting"])
}

// notices connects the letters to the real services that word the news.
func (w *letterWorld) notices(l *Letters) (*NotificationService, *GroupService, *noDevices) {
	groups := repositories.NewGroupRepository(w.db)
	push := &noDevices{}
	notes := NewNotificationServiceWithMail(repositories.NewNotificationRepository(w.db), repositories.NewActivityRepository(w.db), groups, push, w.box)
	groupSvc := NewGroupService(groups, repositories.NewUserRepository(w.db))
	groupSvc.SetDispatcher(notes)
	claims := NewMemberClaimService(repositories.NewMemberClaimRepository(w.db), nil, groups)
	claims.SetDispatcher(notes)
	l.SetNotices(notes, groupSvc, claims)
	return notes, groupSvc, push
}

// noDevices is a push service nobody has registered a phone with.
type noDevices struct{ PushService }

func (*noDevices) SendToUser(uuid.UUID, string) error { return nil }

// saysMovedOut saves asker's "Moved out" about gone, and tells nobody.
func (w *letterWorld) saysMovedOut(household, gone, asker uuid.UUID) {
	w.t.Helper()
	leavesOn := time.Now().AddDate(0, 0, 7)
	_, err := repositories.NewGroupRepository(w.db).ChangeMember(context.Background(),
		repositories.MemberQuestion{GroupID: household, UserID: gone, Stay: true},
		func(repositories.HouseholdNow) (repositories.MemberChange, error) {
			return repositories.MemberChange{Stay: &repositories.Stay{LeavesOn: &leavesOn, AskedBy: &asker, Pass: turnsAfterStay(gone, leavesOn)}}, nil
		})
	require.NoError(w.t, err)
}

// "Moved out" is said, and the server dies before it tells anyone; email is
// down when the next one takes over. The person asked about still hears it,
// once, by email and in the app.
func TestLetters_MovedOutSurvivesCrashAndOutage(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	asker, gone := w.user("ann@example.com", "en"), w.user("ben@example.com", "de")
	var household uuid.UUID
	require.NoError(t, w.db.QueryRow(ctx, "INSERT INTO groups (id, name, created_by) VALUES (gen_random_uuid(), 'Home', $1) RETURNING id", asker).Scan(&household))
	for _, id := range []uuid.UUID{asker, gone} {
		_, err := w.db.Exec(ctx, "INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES (gen_random_uuid(), $1, $2, 'member', now())", household, id)
		require.NoError(t, err)
	}
	w.saysMovedOut(household, gone, asker)

	l := w.server()
	w.notices(l)
	w.box.set(errRefused)
	l.Deliver(ctx)
	assert.Zero(t, w.box.tried(), "the server that took the request has its minute first")
	w.pass(61 * time.Second)
	l.Deliver(ctx)
	var inbox int
	count := func() int {
		require.NoError(t, w.db.QueryRow(ctx, "SELECT count(*) FROM notifications WHERE user_id = $1 AND type = 'moved_out'", gone).Scan(&inbox))
		return inbox
	}
	assert.Equal(t, 1, count())
	assert.Equal(t, 1, w.box.tried())

	w.pass(26 * time.Hour)
	w.box.set(nil)
	l.Deliver(ctx)
	got := w.box.all()
	require.Len(t, got, 1)
	assert.Equal(t, "ben@example.com", got[0].to)
	w.pass(time.Hour)
	l.Deliver(ctx)
	assert.Len(t, w.box.all(), 1)
	assert.Equal(t, 1, count())
	assert.Zero(t, w.states()["waiting"], w.states())
}

// Taken back while the mail waited: nobody is told of what no longer stands.
func TestLetters_NothingSaidThatNoLongerStands(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	asker, gone := w.user("ann@example.com", "en"), w.user("ben@example.com", "de")
	var household uuid.UUID
	require.NoError(t, w.db.QueryRow(ctx, "INSERT INTO groups (id, name, created_by) VALUES (gen_random_uuid(), 'Home', $1) RETURNING id", asker).Scan(&household))
	for _, id := range []uuid.UUID{asker, gone} {
		_, err := w.db.Exec(ctx, "INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES (gen_random_uuid(), $1, $2, 'member', now())", household, id)
		require.NoError(t, err)
	}
	w.saysMovedOut(household, gone, asker)
	l := w.server()
	w.notices(l)
	w.box.set(errRefused)
	w.pass(61 * time.Second)
	l.Deliver(ctx)
	_, err := w.db.Exec(ctx, "UPDATE group_memberships SET leaves_on = NULL, leave_requested_by = NULL WHERE user_id = $1", gone)
	require.NoError(t, err)
	w.box.set(nil)
	w.pass(time.Hour)
	l.Deliver(ctx)
	assert.Empty(t, w.box.all())
}

// A claim is made and the server dies before it tells anyone: the guest and
// the housemates still hear it, once.
func TestLetters_ClaimSurvivesACrash(t *testing.T) {
	ctx := context.Background()
	w := newLetterWorld(t)
	claimer, guest, housemate := w.user("ann@example.com", "en"), w.user("guest@example.com", "en"), w.user("cem@example.com", "en")
	var household uuid.UUID
	require.NoError(t, w.db.QueryRow(ctx, "INSERT INTO groups (id, name, created_by) VALUES (gen_random_uuid(), 'Home', $1) RETURNING id", claimer).Scan(&household))
	for _, id := range []uuid.UUID{claimer, guest, housemate} {
		_, err := w.db.Exec(ctx, "INSERT INTO group_memberships (id, group_id, user_id, role, joined_at) VALUES (gen_random_uuid(), $1, $2, 'member', now())", household, id)
		require.NoError(t, err)
	}
	_, err := repositories.NewMemberClaimRepository(w.db).ChangeClaim(ctx, household, guest, func(repositories.ClaimNow) (repositories.ClaimChange, error) {
		return repositories.ClaimChange{ClaimedBy: &claimer}, nil
	})
	require.NoError(t, err)

	l := w.server()
	w.notices(l)
	told := func() (n int) {
		require.NoError(t, w.db.QueryRow(ctx, "SELECT count(*) FROM notifications WHERE user_id = ANY($1)", []uuid.UUID{guest, housemate}).Scan(&n))
		return n
	}
	l.Deliver(ctx)
	assert.Zero(t, told(), "the server that took the request has its minute first")
	w.pass(61 * time.Second)
	l.Deliver(ctx)
	assert.Equal(t, 2, told())
	w.pass(time.Hour)
	l.Deliver(ctx)
	assert.Equal(t, 2, told())
}
