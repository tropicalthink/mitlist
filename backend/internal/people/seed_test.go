package people

import (
	"context"
	"fmt"
	"math/rand/v2"
	"net/url"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// ownDatabase makes a migrated database beside the test one, so that counting
// everybody counts only who the test put there.
func ownDatabase(t *testing.T) *pgxpool.Pool {
	t.Helper()
	base := os.Getenv("TEST_DATABASE_URL")
	if base == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	admin, err := pgx.Connect(ctx, base)
	require.NoError(t, err)
	name := "mitlist_people_" + uuid.NewString()[:8]
	_, err = admin.Exec(ctx, "CREATE DATABASE "+name)
	require.NoError(t, err)
	u, err := url.Parse(base)
	require.NoError(t, err)
	u.Path = "/" + name
	pool := openDatabase(t, u.String())
	t.Cleanup(func() {
		pool.Close()
		_, _ = admin.Exec(ctx, "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)")
		_ = admin.Close(ctx)
	})
	return pool
}

func openDatabase(t *testing.T, url string) *pgxpool.Pool {
	t.Helper()
	require.NoError(t, db.RunMigrations(&config.Config{DatabaseURL: url}, logger.New("test", logger.WithLevel("error"))))
	pool, err := pgxpool.New(context.Background(), url)
	require.NoError(t, err)
	return pool
}

// town is a made-up population: every kind of person the rules know.
type town struct {
	r    *rand.Rand
	now  time.Time
	rows map[string][][]any
	n    int
	kind map[string]int
	of   map[uuid.UUID]string
	// mails keeps addresses apart.
	mails int
}

var townColumns = map[string][]string{
	"users":                       {"id", "email", "password_hash", "first_name", "last_name", "is_active", "is_verified", "is_guest", "created_at", "guest_last_seen_at", "guest_locked_at", "last_active_at", "language", "time_zone"},
	"oauth_accounts":              {"user_id", "provider", "provider_user_id"},
	"auth_sessions":               {"jti", "family_id", "user_id", "roles", "created_at", "expires_at"},
	"groups":                      {"id", "name", "created_by", "created_at"},
	"group_memberships":           {"group_id", "user_id", "role", "joined_at"},
	"group_invites":               {"group_id", "code", "expires_at", "created_by"},
	"lists":                       {"id", "group_id", "name", "type", "created_at"},
	"list_items":                  {"list_id", "name", "added_by", "created_at"},
	"pinwall_posts":               {"group_id", "user_id", "content", "created_at"},
	"expenses":                    {"group_id", "payer_id", "amount", "description", "category", "date", "created_at", "created_by"},
	"attachments":                 {"group_id", "user_id", "purpose", "object_key", "content_type", "byte_size", "status", "created_at"},
	"device_tokens":               {"user_id", "platform", "token", "created_at"},
	"push_subscriptions":          {"user_id", "endpoint", "p256dh", "auth", "created_at"},
	"billing_supporter_purchases": {"id", "user_id", "provider", "provider_order_id", "provider_customer_id", "product_id", "status", "amount_cents", "currency", "created_at"},
	"email_verification_tokens":   {"token_hash", "expires_at", "created_at", "email", "password_hash"},
}

var townOrder = []string{"users", "oauth_accounts", "auth_sessions", "groups", "group_memberships", "group_invites", "lists", "list_items",
	"pinwall_posts", "expenses", "attachments", "device_tokens", "push_subscriptions", "billing_supporter_purchases", "email_verification_tokens"}

func (t *town) put(table string, row ...any) { t.rows[table] = append(t.rows[table], row) }

func (t *town) ago(days float64) time.Time {
	return t.now.Add(-time.Duration(days * float64(day)))
}

func (t *town) between(from, to float64) float64 { return from + t.r.Float64()*(to-from) }

// person makes somebody who started some days ago and was here on days (as
// days ago, the newest last).
func (t *town) person(kind, email string, started float64, here []float64) uuid.UUID {
	t.n++
	t.kind[kind]++
	id := uuid.New()
	t.of[id] = kind
	guest := email == ""
	if guest {
		email = "guest-" + id.String() + "@guests.invalid"
	}
	last := t.ago(started)
	roles := "null"
	var guestSeen any
	if guest {
		roles = `["guest"]`
	}
	for _, d := range append([]float64{started}, here...) {
		at := t.ago(d)
		if at.After(last) {
			last = at
		}
		t.put("auth_sessions", uuid.NewString(), uuid.New(), id, roles, at, at.Add(30*day))
	}
	if guest {
		guestSeen = last
	}
	var locked any
	active := true
	if guest && t.now.Sub(last) > 30*day {
		active, locked = false, last.Add(30*day)
	}
	languages := []string{"de", "de", "de", "en", "en", "fr", "es", "nl"}
	zones := []string{"Europe/Berlin", "Europe/Berlin", "Europe/Vienna", "Europe/London", "Europe/Paris", "Europe/Madrid", "Europe/Amsterdam", "America/New_York"}
	i := t.r.IntN(len(languages))
	hash := ""
	if !guest {
		switch t.r.IntN(10) {
		case 0, 1, 2, 3, 4, 5:
			t.put("oauth_accounts", id, "google", uuid.NewString())
		case 6:
			t.put("oauth_accounts", id, "apple", uuid.NewString())
		default:
			hash = "x"
		}
	}
	t.put("users", id, email, hash, "Made", "Up", active, !guest, guest, t.ago(started), guestSeen, locked, last, languages[i], zones[i])
	switch t.r.IntN(5) {
	case 0:
		t.put("device_tokens", id, "ios", uuid.NewString(), t.ago(started))
	case 1, 2:
		t.put("device_tokens", id, "android", uuid.NewString(), t.ago(started))
	case 3:
		t.put("push_subscriptions", id, "https://push.invalid/"+uuid.NewString(), "x", "x", t.ago(started))
	}
	return id
}

// home puts people into a household with a list; the first made it and
// invited the others.
func (t *town) home(started float64, people ...uuid.UUID) (home, list uuid.UUID) {
	home, list = uuid.New(), uuid.New()
	t.put("groups", home, "Made up", people[0], t.ago(started))
	t.put("lists", list, home, "Made up", "shopping", t.ago(started))
	for i, p := range people {
		role := "member"
		if i == 0 {
			role = "admin"
		} else {
			t.put("group_invites", home, uuid.NewString()[:12], t.ago(max(started-0.1, 0)).Add(7*day), people[0])
		}
		t.put("group_memberships", home, p, role, t.ago(max(started-0.2*float64(i), 0)))
	}
	return home, list
}

func (t *town) items(list, by uuid.UUID, from, to float64, n int) {
	for range n {
		t.put("list_items", list, "Made up", by, t.ago(t.between(to, from)))
	}
}

func (t *town) mail(first string) string {
	domains := []string{"gmail.com", "gmail.com", "gmail.com", "gmx.de", "web.de", "icloud.com", "outlook.com", "posteo.de", "proton.me", "t-online.de"}
	t.mails++
	return fmt.Sprintf("%s.%d@%s", first, 100+t.mails, domains[t.r.IntN(len(domains))])
}

var townNames = []string{"anna", "ben", "carla", "deniz", "elif", "finn", "greta", "hugo", "ines", "jonas", "karim", "lena", "mia", "noah", "olga", "paul", "rosa", "sami", "tom", "yusuf"}

func (t *town) name() string { return townNames[t.r.IntN(len(townNames))] }

// habit is a visit every few days since they started.
func (t *town) habit(started, until float64) (here []float64) {
	step := t.between(1, 4)
	for d := started - step; d > until; d -= step * t.between(0.5, 1.5) {
		here = append(here, d)
	}
	return here
}

func newTown(now time.Time, size int) *town {
	t := &town{r: rand.New(rand.NewPCG(7, 7)), now: now, rows: map[string][][]any{}, kind: map[string]int{}, of: map[uuid.UUID]string{}}
	emailOrGuest := func(guest float64) string {
		if t.r.Float64() < guest {
			return ""
		}
		return t.mail(t.name())
	}
	// Our own and the store's testers, once.
	for _, who := range []string{"mohamad", "support", "phone-check"} {
		id := t.person("ours", who+"@mitlist.me", 90, t.habit(90, 0))
		t.home(90, id)
	}
	for i := range 6 {
		t.person("test", fmt.Sprintf("test%d@example.com", i), 50, nil)
	}
	for t.n < size {
		// Most people came lately, as an app grows.
		started := t.r.Float64() * t.r.Float64() * 180
		switch p := t.r.Float64(); {
		case p < 0.16: // a flat that uses it
			started = max(started, 9)
			mates := make([]uuid.UUID, 2+t.r.IntN(4))
			for i := range mates {
				mates[i] = t.person("flat", emailOrGuest(0.35*min(float64(i), 1)), max(started-0.2*float64(i), 0), t.habit(started, 0))
			}
			home, list := t.home(started, mates...)
			for _, m := range mates {
				t.items(list, m, started, 0, 5+t.r.IntN(40))
				if t.r.IntN(2) == 0 {
					t.put("pinwall_posts", home, m, "Made up", t.ago(t.between(0, started)))
					t.put("expenses", home, m, int64(1000), "Made up", "other", t.ago(1), t.ago(t.between(0, started)), m)
				}
				if t.r.IntN(4) == 0 {
					t.put("attachments", home, m, "expense_receipt", uuid.NewString(), "image/jpeg", int64(200_000+t.r.IntN(3_000_000)), "ready", t.ago(t.between(0, started)))
				}
			}
			if t.r.IntN(15) == 0 {
				t.put("billing_supporter_purchases", uuid.New(), mates[0], "polar", uuid.NewString(), "x", "x", "paid", 1500, "EUR", t.ago(started/2))
			}
		case p < 0.26: // alone, and keeps coming
			started = max(started, 9)
			id := t.person("alone", emailOrGuest(0.3), started, t.habit(started, 0))
			_, list := t.home(started, id)
			t.items(list, id, started, 0, 3+t.r.IntN(30))
		case p < 0.38: // tried it these days
			started = t.between(3.5, 13)
			id := t.person("trying", emailOrGuest(0.5), started, []float64{started - 1.2})
			_, list := t.home(started, id)
			t.items(list, id, started, started-1.2, 2+t.r.IntN(6))
		case p < 0.46: // came yesterday
			id := t.person("new", emailOrGuest(0.6), t.between(0, 2.8), nil)
			t.home(1, id)
		case p < 0.88: // looked once
			started = max(started, 16)
			id := t.person("once", emailOrGuest(0.5), started, nil)
			_, list := t.home(started, id)
			t.items(list, id, started, started-0.01, t.r.IntN(5))
		case p < 0.94: // used it, then stopped
			started = max(started, 60)
			id := t.person("left", emailOrGuest(0.2), started, t.habit(started, 40))
			_, list := t.home(started, id)
			t.items(list, id, started, 40, 10+t.r.IntN(20))
		case p < 0.943: // a wave of robots with throw-away addresses
			at := t.between(2, 60)
			for i := range min(40, max(12, size/50)) {
				t.person("robot", fmt.Sprintf("x%dq%d@mailinator.com", t.r.IntN(1e6), i), at-t.r.Float64()*0.004, nil)
			}
		case p < 0.946: // fills the storage and invites the world
			id := t.person("hoarder", t.mail("deals"), started, nil)
			home, _ := t.home(started, id)
			for range 60 {
				t.put("attachments", home, id, "expense_receipt", uuid.NewString(), "image/jpeg", int64(9_000_000), "ready", t.ago(started))
			}
			for range 45 {
				t.put("group_invites", home, uuid.NewString()[:12], t.ago(started).Add(7*day), id)
			}
		default: // never entered the code
			at := t.ago(t.between(0, 5))
			t.kind["waiting"]++
			t.n++
			t.put("email_verification_tokens", uuid.NewString(), at.Add(30*time.Minute), at, t.mail(t.name()), "x")
		}
	}
	return t
}

func (t *town) write(test *testing.T, pool *pgxpool.Pool) {
	test.Helper()
	ctx := context.Background()
	for _, table := range townOrder {
		_, err := pool.CopyFrom(ctx, pgx.Identifier{table}, townColumns[table], pgx.CopyFromRows(t.rows[table]))
		require.NoError(test, err, table)
	}
	_, err := pool.Exec(ctx, "ANALYZE")
	require.NoError(test, err)
}
