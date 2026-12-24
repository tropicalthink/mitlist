package people

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"strconv"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type intake struct {
	days map[string]map[string]int64
	n    int
	down bool
}

func (in *intake) serve(t *testing.T) *httptest.Server {
	name, group := regexp.MustCompile(`^[a-z][a-z0-9_]{0,63}$`), 40
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if in.down {
			w.WriteHeader(http.StatusBadGateway)
			return
		}
		require.Equal(t, "/api/v1/intake/metrics", r.URL.Path)
		require.Equal(t, "srv_made_up", r.Header.Get("X-App-Key"))
		var body struct {
			Day     string   `json:"day"`
			Metrics []Metric `json:"metrics"`
		}
		require.NoError(t, json.NewDecoder(r.Body).Decode(&body))
		// What Staffroom's intake accepts (AppMetricsInputSchema).
		require.NotEmpty(t, body.Metrics)
		require.LessOrEqual(t, len(body.Metrics), 64)
		of := map[string]int64{}
		for _, m := range body.Metrics {
			require.Regexp(t, name, m.Name)
			require.NotContains(t, of, m.Name, "twice")
			require.LessOrEqual(t, len(m.Label), 80)
			require.LessOrEqual(t, len(m.Group), group)
			require.Contains(t, []string{"count", "percent", "bytes"}, m.Unit)
			require.GreaterOrEqual(t, m.Value, int64(0))
			of[m.Name] = m.Value
		}
		in.days[body.Day] = of
		in.n++
	}))
	t.Cleanup(srv.Close)
	return srv
}

func TestNumbersAreSentOncePerDayAndCatchUp(t *testing.T) {
	pool := ownDatabase(t)
	ctx := context.Background()
	now := time.Now().UTC().Truncate(time.Second)
	// Everybody the town has, and the same for each kind counted by hand.
	tn := newTown(now, 400)
	tn.write(t, pool)
	in := &intake{days: map[string]map[string]int64{}}
	cfg := &config.Config{StaffroomURL: in.serve(t).URL + "/", StaffroomMetricsKey: "srv_made_up", MailFromEmail: "noreply@mitlist.me"}
	n := NewNumbers(cfg, pool, logger.New("test", logger.WithLevel("error")))

	in.down = true
	n.Run()
	require.Zero(t, in.n)
	in.down = false
	n.Run()
	require.Len(t, in.days, backfill, "days missed are made up for")
	require.NotContains(t, in.days, now.Format(time.DateOnly), "a day is sent when it is over")
	yesterday := now.AddDate(0, 0, -1).Format(time.DateOnly)
	of := in.days[yesterday]
	require.NotContains(t, of, "mails_sent", "a server that does not count mail says nothing about it")

	sent := in.n
	n.Run()
	require.Equal(t, sent, in.n, "a day that arrived is not sent again")
	n.now = func() time.Time { return now.AddDate(0, 0, 1) }
	n.Run()
	require.Equal(t, sent+1, in.n)
	require.Contains(t, in.days, now.Format(time.DateOnly))

	// The parts add up, and nobody robotic is among the newcomers.
	require.Equal(t, of["accounts"]+of["guests"], of["people_real"]+of["people_trying"]+of["people_early"]+of["people_quiet"])
	require.GreaterOrEqual(t, of["people_ours"], int64(tn.kind["ours"]+tn.kind["test"]))
	require.GreaterOrEqual(t, of["people_spam"], int64(tn.kind["robot"]*9/10))
	require.LessOrEqual(t, of["active_day"], of["active_week"])
	require.LessOrEqual(t, of["active_week"], of["active_month"])

	// With the table there, a day it knows is counted, and one before it not.
	_, err := pool.Exec(ctx, `
		CREATE TABLE daily_counts (day DATE, what TEXT, outcome TEXT, count BIGINT, PRIMARY KEY (day, what, outcome))`)
	require.NoError(t, err)
	d := now.Truncate(day).AddDate(0, 0, -1)
	_, err = pool.Exec(ctx, `INSERT INTO daily_counts VALUES
		($1, 'email_tip', 'sent', 5), ($1, 'email_signup_code', 'sent', 2), ($1, 'email_signup_code', 'retried', 9),
		($1, 'email_notice', 'failed', 1), ($1, 'push', 'accepted', 40), ($1, 'guest_phone', 'let_in', 3),
		($1, 'guest_phone', 'refused_app_check_invalid', 4), ($1, 'guest_web', 'refused_too_many', 1),
		($1, 'guest_upgrade', 'begun', 6), ($1, 'signup', 'begun', 7)`, d)
	require.NoError(t, err)
	values := func(d time.Time) map[string]int64 {
		got, err := n.Of(ctx, d)
		require.NoError(t, err)
		of := map[string]int64{}
		for _, m := range got {
			of[m.Name] = m.Value
		}
		return of
	}
	of = values(d)
	require.EqualValues(t, 7, of["mails_sent"])
	require.EqualValues(t, 1, of["mails_failed"])
	require.EqualValues(t, 40, of["pushes_sent"])
	require.EqualValues(t, 0, of["pushes_failed"])
	require.EqualValues(t, 5, of["guests_refused"])
	require.EqualValues(t, 7, of["signups_begun"])
	require.NotContains(t, values(d.AddDate(0, 0, -1)), "mails_sent")
}

// What the rules say of a whole made-up town, through the real queries.
func TestATownIsJudgedRight(t *testing.T) {
	pool := ownDatabase(t)
	now := time.Now().UTC()
	tn := newTown(now, 3000)
	tn.write(t, pool)
	all, err := (&reader{db: pool, asOf: now, own: "mitlist.me"}).read(context.Background())
	require.NoError(t, err)
	said := map[string]map[Is]int{}
	for _, s := range all {
		k := tn.of[s.ID]
		if said[k] == nil {
			said[k] = map[Is]int{}
		}
		said[k][judge(s, now).Is]++
	}
	t.Log(said)
	share := func(kind string, is Is) float64 { return float64(said[kind][is]) / float64(tn.kind[kind]) }
	require.Equal(t, 1.0, share("ours", Ours))
	require.Equal(t, 1.0, share("test", Test))
	require.GreaterOrEqual(t, share("robot", Spam), 0.95)
	require.GreaterOrEqual(t, share("flat", Real), 0.9)
	require.Equal(t, 1.0, share("new", Early))
	require.GreaterOrEqual(t, share("once", Quiet), 0.95)
	for _, kind := range []string{"flat", "alone", "trying", "new", "once", "left"} {
		require.LessOrEqual(t, share(kind, Spam), 0.005, "%s taken for spam", kind)
	}
}

func TestNumbersOfAKnownDay(t *testing.T) {
	pool := ownDatabase(t)
	now := time.Now().UTC().Truncate(day).Add(time.Hour)
	tn := newTown(now, 0)
	tn.rows, tn.kind, tn.n = map[string][][]any{}, map[string]int{}, 0
	// Ten people who started ten days ago in the same hour as nobody else;
	// four came back the next day, five live with someone.
	var ids []string
	for i := range 10 {
		var here []float64
		if i < 4 {
			here = []float64{9.0 - 0.3}
		}
		started := 10.0 - 0.09*float64(i)
		id := tn.person("p", fmt.Sprintf("p%d@posteo.de", i), started, here)
		ids = append(ids, id.String())
		_, list := tn.home(started, id)
		if i%2 == 0 {
			tn.items(list, id, started, started-0.5, 1)
		}
	}
	tn.write(t, pool)
	n := &Numbers{db: pool, now: time.Now}
	got, err := n.Of(context.Background(), now.Truncate(day).AddDate(0, 0, -1))
	require.NoError(t, err)
	of := map[string]int64{}
	for _, m := range got {
		of[m.Name] = m.Value
	}
	require.EqualValues(t, 10, of["accounts"], ids)
	require.EqualValues(t, 50, of["first_item"])
	require.EqualValues(t, 40, of["back_next_day"])
	require.EqualValues(t, 0, of["with_others"])
	require.EqualValues(t, 10, of["homes_alone"])
	require.EqualValues(t, 0, of["new_google"]+of["new_apple"]+of["new_email"]+of["new_guests"])
	require.NotContains(t, of, "back_week", "nobody started long enough ago to say")
}

// TestPeopleAtScale measures reading everybody, which is what a cold page and
// each day's numbers cost. MITLIST_SCALE=1; MITLIST_PEOPLE sets how many.
func TestPeopleAtScale(t *testing.T) {
	if os.Getenv("MITLIST_SCALE") == "" {
		t.Skip("MITLIST_SCALE not set")
	}
	size, _ := strconv.Atoi(os.Getenv("MITLIST_PEOPLE"))
	pool := ownDatabase(t)
	tn := newTown(time.Now().UTC(), max(size, 50_000))
	tn.write(t, pool)
	ctx := context.Background()
	t.Logf("%d people, %d sessions, %d items: %v", tn.n, len(tn.rows["auth_sessions"]), len(tn.rows["list_items"]), tn.kind)
	time.Sleep(time.Second)

	at := time.Now()
	n := &Numbers{db: pool, own: "mitlist.me", now: time.Now}
	_, err := n.Of(ctx, time.Now().UTC().Truncate(day).AddDate(0, 0, -1))
	require.NoError(t, err)
	t.Logf("one day's numbers: %v", time.Since(at))

	at = time.Now()
	s := &Service{db: pool, now: time.Now, boards: &boards{db: pool, own: "mitlist.me", now: time.Now}}
	o, err := s.Overview(ctx)
	t.Logf("first overview: %v %v (%v)", time.Since(at), o, err)
	for s.boards.now(); err != nil; o, err = s.Overview(ctx) {
		require.ErrorIs(t, err, errCounting)
	}
	at = time.Now()
	o, err = s.Overview(ctx)
	require.NoError(t, err)
	t.Logf("overview again: %v %+v", time.Since(at), o)
	for _, a := range []Ask{{}, {Is: []Is{Spam}}, {Search: "anna."}, {Kind: KindGuest, Sort: "seen", Page: 9}, {Kind: KindWaiting}} {
		at = time.Now()
		l, err := s.list(ctx, a)
		require.NoError(t, err)
		t.Logf("list %+v: %v, %d", a, time.Since(at), l.Total)
	}
	l, err := s.list(ctx, Ask{Home: "shared", Sort: "days"})
	require.NoError(t, err)
	at = time.Now()
	_, err = s.person(ctx, l.Rows[0].ID)
	require.NoError(t, err)
	t.Logf("one person: %v", time.Since(at))
}

// TestSeedDemo fills the database MITLIST_PEOPLE_DEMO names with made-up
// people, to look at the pages with (docs/people-and-numbers.md).
func TestSeedDemo(t *testing.T) {
	url := os.Getenv("MITLIST_PEOPLE_DEMO")
	if url == "" {
		t.Skip("MITLIST_PEOPLE_DEMO not set")
	}
	size, _ := strconv.Atoi(os.Getenv("MITLIST_PEOPLE"))
	pool := openDatabase(t, url)
	defer pool.Close()
	tn := newTown(time.Now().UTC(), max(size, 3000))
	tn.write(t, pool)
	t.Logf("%d people: %v", tn.n, tn.kind)
}
