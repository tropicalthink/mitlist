package watch

import (
	"context"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/testdb"
)

// inbox is the person outages are told to.
type inbox struct {
	mu    sync.Mutex
	got   []Outage
	fails bool
}

func (i *inbox) report(o Outage) bool {
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.fails {
		return false
	}
	i.got = append(i.got, o)
	return true
}

func age(t *testing.T, db *pgxpool.Pool, by string) {
	t.Helper()
	ctx := context.Background()
	_, err := db.Exec(ctx, "UPDATE outages SET opened_at = opened_at - $1::interval, last_fail_at = last_fail_at - $1::interval, report_lease = NULL", by)
	require.NoError(t, err)
}

// Two servers see the same refused key for days: one report when it starts,
// one when it is over, whatever else happens in between.
func TestTwoServersOneOutageTwoReports(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	c := newClock()
	person := &inbox{}
	a, b := boardAt(c), boardAt(c)
	wa, wb := NewWatcher(db, a, nil, person.report), NewWatcher(db, b, nil, person.report)
	fail := func(on *Board) { on.Note(MailSES, sesRefuses()); on.Note(MailSES, sesRefuses()) }

	fail(a)
	b.InUse(MailSES, time.Hour, nil)
	wa.Step(ctx)
	wb.Step(ctx)
	require.True(t, b.Down(MailSES), "the other server knows without having mailed anything")
	fail(b)
	for range 50 { // days of refused mail
		c.pass(time.Hour)
		fail(a)
		fail(b)
		wa.Step(ctx)
		wb.Step(ctx)
	}
	require.Len(t, person.got, 1)
	require.Equal(t, Credentials, person.got[0].Kind)
	require.Nil(t, person.got[0].ClosedAt)

	// The key is replaced. One server has mailed; the other is still down.
	a.Note(MailSES, nil)
	wa.Step(ctx)
	require.False(t, a.Down(MailSES), "its own success outweighs what the other last said")
	age(t, db, "11 minutes")
	c.pass(time.Second)
	a.Note(MailSES, nil)
	wa.Step(ctx)
	require.Len(t, person.got, 1, "not over while one server cannot get through")
	b.Note(MailSES, nil)
	wb.Step(ctx)
	wa.Step(ctx)
	require.Len(t, person.got, 2)
	require.NotNil(t, person.got[1].ClosedAt)

	now, err := ReadNow(ctx, db)
	require.NoError(t, err)
	require.Empty(t, now.Open)
	require.NotNil(t, now.Heard)
}

// The reporter is down as well: the report waits, and a restart keeps it.
func TestAReportWaitsUntilItGetsOut(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	c := newClock()
	person := &inbox{fails: true}
	first := boardAt(c)
	w := NewWatcher(db, first, nil, person.report)
	first.Note(MailSES, sesRefuses())
	first.Note(MailSES, sesRefuses())
	w.Step(ctx)
	require.Empty(t, person.got)
	w.leave()

	person.fails = false
	_, err := db.Exec(ctx, "UPDATE outages SET report_lease = now() - interval '1 second'")
	require.NoError(t, err)
	NewWatcher(db, boardAt(c), nil, person.report).Step(ctx)
	require.Len(t, person.got, 1)
}

// A provider that was taken out of the settings leaves no open outage.
func TestAnOutageOfAServiceNobodyUsesAnyMoreEnds(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	c := newClock()
	person := &inbox{}
	old := boardAt(c)
	w := NewWatcher(db, old, nil, person.report)
	old.Note(FXRates, As(Credentials, context.Canceled)) // not counted: given up on
	old.Note(FXRates, As(Credentials, sesRefuses()))
	old.Note(FXRates, As(Credentials, sesRefuses()))
	w.Step(ctx)
	require.Len(t, person.got, 1)
	w.leave()
	NewWatcher(db, boardAt(c), nil, person.report).Step(ctx)
	require.Len(t, person.got, 1, "a restart alone ends nothing")
	age(t, db, "31 minutes")
	NewWatcher(db, boardAt(c), nil, person.report).Step(ctx)
	require.Len(t, person.got, 2)
}

// The database is away: the board goes on alone and nothing waits.
func TestTheDatabaseBeingAwayStopsNothing(t *testing.T) {
	db := testdb.New(t)
	c := newClock()
	b := boardAt(c)
	w := NewWatcher(db, b, NewGates(), nil)
	db.Close()
	b.Note(MailSES, sesRefuses())
	w.Step(context.Background())
	b.Note(MailSES, sesRefuses())
	require.True(t, b.Down(MailSES))
}

// Every new phone guest is refused from one day on.
func TestAGateNobodyGetsThroughOpensAnOutage(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	c := newClock()
	person := &inbox{}
	g := NewGates()
	g.now = c.now
	w := NewWatcher(db, boardAt(c), g, person.report)
	try := func(who string, through bool) {
		g.Tried(GateGuestPhone, who, through)
		c.pass(11 * time.Minute)
		w.Step(ctx)
		// The database's clock is the real one: this try was an hour ago.
		_, err := db.Exec(ctx, "UPDATE gate_counts SET hour = hour - interval '1 hour' * (1 + (SELECT count(*) FROM gate_counts))")
		require.NoError(t, err)
	}
	for i := range 6 {
		try("early"+string(rune('a'+i)), true)
	}
	for range 30 {
		try("one phone trying all night", false)
	}
	require.Empty(t, person.got, "one phone is not everybody")
	n := 0
	for ; len(person.got) == 0 && n < 30; n++ {
		try("phone"+string(rune('a'+n)), false)
	}
	t.Logf("told after %d refused phones", n)
	require.Less(t, n, 10)
	require.Equal(t, Nobody, person.got[0].Kind)
	require.Equal(t, GateGuestPhone.Service(), person.got[0].Service)
	for i := range 6 {
		try("late"+string(rune('a'+i)), true)
	}
	require.Len(t, person.got, 2, "it ends once people get in again")

	var stored string
	require.NoError(t, db.QueryRow(ctx, "SELECT string_agg(gate_counts::text, ' ') FROM gate_counts").Scan(&stored))
	require.NotContains(t, stored, "phonea")
}

func TestSilenceIsAskedOnlyOfGatesInUse(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	_, err := db.Exec(ctx, `
		INSERT INTO gate_counts (gate, hour, passed) SELECT g, now() - make_interval(days => d), 15
			FROM generate_series(4, 31) d, unnest(ARRAY['refresh', 'signin_google', 'guest_web']) g;
		INSERT INTO gate_states (gate, last_tried_at) VALUES
			('refresh', now() - interval '4 days'), ('signin_google', now() - interval '4 days'), ('guest_web', now() - interval '1 day')`)
	require.NoError(t, err)
	require.NoError(t, Silence(ctx, db, []Gate{GateRefresh, GateGuestWeb}))
	now, err := ReadNow(ctx, db)
	require.NoError(t, err)
	require.Len(t, now.Open, 1)
	require.Equal(t, GateRefresh.Service(), now.Open[0].Service)
	require.NoError(t, Silence(ctx, db, []Gate{GateGuestWeb}))
	now, err = ReadNow(ctx, db)
	require.NoError(t, err)
	require.Empty(t, now.Open, "switched off on purpose")
}

// One server's clock is hours off, and then jumps: what is shared is told in
// the database's time, so neither misreads the other.
func TestClocksThatDisagree(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	person := &inbox{}
	for _, off := range []time.Duration{-5 * time.Hour, 5 * time.Hour} {
		right, wrong := newClock(), newClock()
		wrong.pass(off)
		a, b := boardAt(right), boardAt(wrong)
		wa, wb := NewWatcher(db, a, nil, person.report), NewWatcher(db, b, nil, person.report)
		b.InUse(MailSES, time.Hour, nil)
		b.Note(MailSES, nil)
		pass := func(d time.Duration) { right.pass(d); wrong.pass(d) }
		pass(time.Second)
		a.Note(MailSES, sesRefuses())
		a.Note(MailSES, sesRefuses())
		wa.Step(ctx)
		wb.Step(ctx)
		require.True(t, b.Down(MailSES), "clock %s off", off)
		now, err := ReadNow(ctx, db)
		require.NoError(t, err)
		require.Len(t, now.Open, 1)
		require.WithinDuration(t, time.Now(), now.Open[0].OpenedAt, time.Minute)

		wrong.pass(-2 * off) // set right, and further
		pass(time.Second)
		a.Note(MailSES, nil)
		wa.Step(ctx)
		wb.Step(ctx)
		require.False(t, a.Down(MailSES))
		require.False(t, b.Down(MailSES), "it is over for both")
		age(t, db, "11 minutes")
		a.Note(MailSES, nil)
		wa.Step(ctx)
		wa.leave()
		wb.leave()
		_, err = db.Exec(ctx, "DELETE FROM outages")
		require.NoError(t, err)
	}
}
