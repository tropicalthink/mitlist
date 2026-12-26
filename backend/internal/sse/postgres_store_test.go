package sse

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"strconv"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/trip"
)

// testDatabase opens the test database and picks a household in it, skipping
// the test without one outside CI.
func testDatabase(ctx context.Context, t *testing.T) (string, *pgxpool.Pool, string) {
	t.Helper()
	url, db := testDatabasePool(ctx, t, nil)
	var groupID string
	if err := db.QueryRow(ctx, `SELECT id::text FROM groups LIMIT 1`).Scan(&groupID); err != nil {
		t.Skipf("no household in the test database: %v", err)
	}
	return url, db, groupID
}

// testDatabasePool opens the test database with configure applied to the
// pool, skipping the test without one outside CI.
func testDatabasePool(ctx context.Context, t *testing.T, configure func(*pgxpool.Config)) (string, *pgxpool.Pool) {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		url = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	cfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	if configure != nil {
		configure(cfg)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err == nil {
		err = db.Ping(ctx)
	}
	if err != nil {
		if os.Getenv("CI") != "" {
			t.Fatalf("test database unavailable in CI: %v", err)
		}
		t.Skipf("test database unavailable: %v", err)
	}
	t.Cleanup(db.Close)
	return url, db
}

// waitRelaying returns once node relays events written by another node to
// its stream ch.
func waitRelaying(ctx context.Context, t *testing.T, db *pgxpool.Pool, groupID string, ch chan []byte) {
	t.Helper()
	other := NewPostgresStore(db, "relay-probe")
	for i := 0; i < 50; i++ {
		probe, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:ready"})
		require.NoError(t, err)
		timeout := time.After(100 * time.Millisecond)
		for {
			select {
			case data := <-ch:
				var event Event
				require.NoError(t, json.Unmarshal(data, &event))
				if event.ID == probe.ID {
					return
				}
				continue
			case <-timeout:
			}
			break
		}
	}
	t.Fatal("the node never started relaying")
}

// waitPresence reads ch until a presence:state lists exactly want.
func waitPresence(t *testing.T, ch chan []byte, want ...string) {
	t.Helper()
	var last []string
	deadline := time.After(5 * time.Second)
	for {
		select {
		case data := <-ch:
			var event Event
			require.NoError(t, json.Unmarshal(data, &event))
			if event.Type != "presence:state" {
				continue
			}
			var state struct {
				UserIDs []string `json:"user_ids"`
			}
			require.NoError(t, json.Unmarshal(event.Payload, &state))
			last = state.UserIDs
			if assert.ObjectsAreEqual(toSet(want), toSet(last)) {
				return
			}
		case <-deadline:
			t.Fatalf("the stream never showed %v here; last presence %v", want, last)
		}
	}
}

// Two housemates on the pinwall board whose streams landed on different API
// nodes see each other as here, and the one leaving is gone from the other's
// board. Before, each node built presence from its own streams only, so with
// two nodes behind one URL housemates on the other node were never shown.
func TestPresenceCrossesNodes(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, db, groupID := testDatabase(ctx, t)
	nodeA, nodeB := New(), New()
	nodeA.SetStore(NewPostgresStore(db, "presence-node-a"))
	defer nodeA.Close()
	nodeB.SetStore(NewPostgresStore(db, "presence-node-b"))
	defer nodeB.Close()

	onB := nodeB.Subscribe(groupID, "user-b")
	nodeB.BroadcastPresence(groupID)
	waitRelaying(ctx, t, db, groupID, onB)

	onA := nodeA.Subscribe(groupID, "user-a")
	nodeA.BroadcastPresence(groupID)
	waitPresence(t, onB, "user-a", "user-b")
	assert.ElementsMatch(t, []string{"user-a", "user-b"}, nodeB.OnlineUserIDs(groupID))

	nodeA.Unsubscribe(groupID, onA)
	nodeA.BroadcastPresence(groupID)
	waitPresence(t, onB, "user-b")
}

// However many households have an app open, the word on who is here is one
// statement, and one with more people than a notification holds does not
// keep the others from being told of.
func TestPresenceOfEveryHouseholdIsOneStatement(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	statements := &countStatements{}
	_, db, groupID := testDatabase(ctx, t)
	_, counted := testDatabasePool(ctx, t, func(cfg *pgxpool.Config) { cfg.ConnConfig.Tracer = statements })
	node := New()
	node.SetStore(NewPostgresStore(db, "one-word-b"))
	defer node.Close()
	ch := node.Subscribe(groupID, "user-b")
	waitRelaying(ctx, t, db, groupID, ch)

	online := map[string][]string{groupID: {"user-a"}}
	for i := range 300 {
		online[uuid.NewString()] = []string{"user-" + strconv.Itoa(i)}
	}
	crowd := uuid.NewString()
	for range 400 {
		online[crowd] = append(online[crowd], uuid.NewString())
	}
	statements.n.Store(0)
	require.NoError(t, NewPostgresStore(counted, "one-word-a").SharePresence(ctx, online))
	assert.EqualValues(t, 1, statements.n.Load())
	waitPresence(t, ch, "user-a", "user-b")
	require.Eventually(t, func() bool { return len(node.OnlineUserIDs(crowd)) == mostReported }, 5*time.Second, 10*time.Millisecond)
}

type countStatements struct{ n atomic.Int64 }

func (c *countStatements) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	c.n.Add(1)
	return ctx
}
func (c *countStatements) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

// A node keeps relaying the other node's events after its listening
// connection drops while the database refuses new connections for a moment,
// and passes on what was written in between. Before, the relay gave up for
// good: its streams stopped showing housemates' changes until a restart,
// with keep-alives hiding it from the app.
func TestWatchSurvivesADatabaseOutage(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	url, writer, groupID := testDatabase(ctx, t)

	const app = "sse-watch-outage-test"
	var down atomic.Bool
	cfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	cfg.ConnConfig.RuntimeParams["application_name"] = app
	cfg.BeforeConnect = func(context.Context, *pgx.ConnConfig) error {
		if down.Load() {
			return errors.New("database unreachable")
		}
		return nil
	}
	listening, err := pgxpool.NewWithConfig(ctx, cfg)
	require.NoError(t, err)
	defer listening.Close()

	watchCtx, stopWatching := context.WithCancel(ctx)
	defer stopWatching()
	events, err := NewPostgresStore(listening, "node-a").Watch(watchCtx)
	require.NoError(t, err)
	other := NewPostgresStore(writer, "node-b")
	// Listening once an event written by the other node comes through.
	ready := false
	for i := 0; i < 50 && !ready; i++ {
		probe, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:ready"})
		require.NoError(t, err)
		timeout := time.After(100 * time.Millisecond)
	drain:
		for {
			select {
			case event := <-events:
				if event.ID == probe.ID {
					ready = true
					break drain
				}
			case <-timeout:
				break drain
			}
		}
	}
	require.True(t, ready, "the relay never started listening")

	down.Store(true)
	_, err = writer.Exec(ctx, `SELECT pg_terminate_backend(pid) FROM pg_stat_activity
		WHERE application_name = $1`, app)
	require.NoError(t, err)
	time.Sleep(1500 * time.Millisecond)
	missed, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:missed"})
	require.NoError(t, err)
	down.Store(false)
	heard, err := other.Append(ctx, Event{GroupID: groupID, Type: "test:heard"})
	require.NoError(t, err)

	got := map[string]bool{}
	deadline := time.After(10 * time.Second)
	for !got[missed.ID] || !got[heard.ID] {
		select {
		case event, open := <-events:
			require.True(t, open, "the relay stopped for good after the outage")
			got[event.ID] = true
		case <-deadline:
			t.Fatalf("after the outage the relay passed on %v, want events %s and %s", got, missed.ID, heard.ID)
		}
	}
}

// A node that stops reporting, because it crashed or lost its database,
// leaves no one shown as here on the other nodes, while a node that keeps
// reporting stays shown however long its people stay.
func TestPresenceOfASilentNodeExpires(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, db, groupID := testDatabase(ctx, t)
	nodeA, nodeB := New(), New()
	nodeA.presenceEvery = 200 * time.Millisecond
	nodeB.presenceEvery = 200 * time.Millisecond
	nodeA.SetStore(NewPostgresStore(db, "silent-node-a"))
	defer nodeA.Close()
	nodeB.SetStore(NewPostgresStore(db, "silent-node-b"))
	defer nodeB.Close()

	onB := nodeB.Subscribe(groupID, "user-b")
	waitRelaying(ctx, t, db, groupID, onB)
	nodeA.Subscribe(groupID, "user-a")
	waitPresence(t, onB, "user-a", "user-b")

	time.Sleep(1500 * time.Millisecond)
	assert.ElementsMatch(t, []string{"user-a", "user-b"}, nodeB.OnlineUserIDs(groupID),
		"a node still reporting was forgotten")

	nodeA.Close()
	waitPresence(t, onB, "user-b")
}

// When the relay's listening connection ends on a failed query while the
// connection itself is fine, that connection does not go back to the pool
// still listening: whoever got it next would sit on every event and presence
// notification of the cluster, buffered without bound, and the relay's next
// listen would add a second one. Repro: the table is held, so the first read
// after LISTEN runs into the statement timeout.
func TestAListenerThatFailsLeavesNoListeningConnectionInThePool(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, writer := testDatabasePool(ctx, t, nil)
	_, pool := testDatabasePool(ctx, t, func(cfg *pgxpool.Config) {
		cfg.MaxConns = 1
		cfg.ConnConfig.RuntimeParams["statement_timeout"] = "300"
	})

	tx, err := writer.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	_, err = tx.Exec(ctx, "LOCK TABLE sse_events IN ACCESS EXCLUSIVE MODE")
	require.NoError(t, err)
	last := int64(-1)
	require.True(t, NewPostgresStore(pool, "listen-error").listen(ctx, make(chan Event, 16), &last), "it got as far as listening")
	require.NoError(t, ctx.Err())

	conn, err := pool.Acquire(ctx)
	require.NoError(t, err)
	defer conn.Release()
	var channels []string
	require.NoError(t, conn.QueryRow(ctx, `SELECT COALESCE(array_agg(c), '{}') FROM pg_listening_channels() c`).Scan(&channels))
	assert.Empty(t, channels, "the pool handed out a connection still listening")
}

// News that ends someone's access is saved with the change that ends it: a
// change that is undone leaves none, and one that is saved is heard once here
// and once on the other node, also when this one dies before it can tell.
func TestNewsSavedAlongWithItsChange(t *testing.T) {
	ctx := context.Background()
	_, db, groupID := testDatabase(ctx, t)
	node := func(origin string) (*Hub, chan []byte) {
		hub := New()
		hub.SetStore(NewPostgresStore(db, origin))
		t.Cleanup(hub.Close)
		ch := hub.Subscribe(groupID, uuid.NewString())
		waitRelaying(ctx, t, db, groupID, ch)
		return hub, ch
	}
	here, hereCh := node("along-here")
	_, thereCh := node("along-there")
	heard := func(ch chan []byte) (n int) {
		for {
			select {
			case data := <-ch:
				var event Event
				require.NoError(t, json.Unmarshal(data, &event))
				if event.Type == "member:left" {
					n++
				}
			case <-time.After(300 * time.Millisecond):
				return n
			}
		}
	}
	change := func(commit, dies bool) {
		save, tell := here.Along(Event{GroupID: groupID, Type: "member:left", Payload: json.RawMessage(`{"user_id":"someone"}`)})
		require.Len(t, save, 1)
		tx, err := trip.New(db).Begin(ctx)
		require.NoError(t, err)
		if !commit {
			save = append(save, trip.Statement{SQL: "SELECT 1 / 0"})
		}
		err = trip.Finish(ctx, tx, save...)
		if !commit {
			require.Error(t, err)
			require.NoError(t, tx.Rollback(ctx))
			return
		}
		require.NoError(t, err)
		if !dies {
			tell()
		}
	}
	change(false, false)
	require.Zero(t, heard(hereCh)+heard(thereCh))
	change(true, false)
	require.Equal(t, 1, heard(hereCh))
	require.Equal(t, 1, heard(thereCh))
	change(true, true)
	require.Equal(t, 1, heard(thereCh))
}

// What a household's log holds of the last moments: its own events, oldest
// first; not older news, not another household's, nothing from before the
// day asked for, and never more rows than asked.
func TestListRecentIsTheHouseholdsLastMoments(t *testing.T) {
	ctx := context.Background()
	_, db, groupID := testDatabase(ctx, t)
	store := NewPostgresStore(db, "recent")
	old, err := store.Append(ctx, Event{GroupID: groupID, Type: "expense:created"})
	require.NoError(t, err)
	_, err = db.Exec(ctx, `UPDATE sse_events SET created_at = NOW() - INTERVAL '1 hour' WHERE id = $1::bigint`, old.ID)
	require.NoError(t, err)
	first, err := store.Append(ctx, Event{GroupID: groupID, Type: "expense:updated"})
	require.NoError(t, err)
	second, err := store.Append(ctx, Event{GroupID: groupID, Type: "expense:deleted"})
	require.NoError(t, err)

	ids := func(within time.Duration, notBefore time.Time, limit int) []string {
		events, err := store.ListRecent(ctx, groupID, within, notBefore, limit)
		require.NoError(t, err)
		// The household is the package's one: other tests left events in it.
		out := []string{}
		for _, e := range events {
			require.Equal(t, groupID, e.GroupID)
			if e.ID == old.ID || e.ID == first.ID || e.ID == second.ID {
				out = append(out, e.ID)
			}
		}
		require.LessOrEqual(t, len(events), limit)
		return out
	}
	require.Equal(t, []string{first.ID, second.ID}, ids(15*time.Second, time.Time{}, 500))
	require.Equal(t, []string{second.ID}, ids(15*time.Second, time.Time{}, 1), "the newest, when there are more than asked for")
	require.Empty(t, ids(15*time.Second, time.Now().Add(time.Minute), 500), "nothing from before the day asked for")
	require.Equal(t, []string{old.ID, first.ID, second.ID}, ids(2*time.Hour, time.Time{}, 500))
}

// What came just before a cursor: this household's events up to it, saved in
// the moments before the event the cursor names, whoever's that is.
func TestListUpToACursor(t *testing.T) {
	ctx := context.Background()
	_, db, groupID := testDatabase(ctx, t)
	store := NewPostgresStore(db, "before")
	add := func(ago string) string {
		event, err := store.Append(ctx, Event{GroupID: groupID, Type: "expense:created"})
		require.NoError(t, err)
		_, err = db.Exec(ctx, `UPDATE sse_events SET created_at = NOW() - $2::interval WHERE id = $1::bigint`, event.ID, ago)
		require.NoError(t, err)
		return event.ID
	}
	// An hour and more ago, so nothing another test left is near.
	old, overtaken, cursor, later := add("62 minutes"), add("3601 seconds"), add("3600 seconds"), add("3599 seconds")

	ids := func(cursor string, within time.Duration, notBefore time.Time, limit int) []string {
		events, err := store.ListUpTo(ctx, groupID, cursor, within, notBefore, limit)
		require.NoError(t, err)
		out := []string{}
		for _, e := range events {
			require.Equal(t, groupID, e.GroupID)
			if e.ID == old || e.ID == overtaken || e.ID == cursor || e.ID == later {
				out = append(out, e.ID)
			}
		}
		return out
	}
	require.Equal(t, []string{overtaken, cursor}, ids(cursor, 15*time.Second, time.Time{}, 500))
	require.Equal(t, []string{old, overtaken, cursor}, ids(cursor, 5*time.Minute, time.Time{}, 500))
	require.Equal(t, []string{cursor}, ids(cursor, 5*time.Minute, time.Time{}, 1), "the newest, when there are more than asked for")
	require.Empty(t, ids(cursor, 15*time.Second, time.Now(), 500), "nothing from before the day asked for")
	require.Empty(t, ids("0", 15*time.Second, time.Time{}, 500))
}
