package handlers

import (
	"bufio"
	"context"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// memoryEventLog is a durable event log in memory, with ids 1, 2, 3...
type memoryEventLog struct {
	mu     sync.Mutex
	events []sse.Event
}

func (m *memoryEventLog) Append(_ context.Context, event sse.Event) (sse.Event, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	event.ID = strconv.Itoa(len(m.events) + 1)
	m.events = append(m.events, event)
	return event, nil
}

func (m *memoryEventLog) ListAfter(_ context.Context, groupID, afterID string, limit int) ([]sse.Event, error) {
	after, err := strconv.Atoi(afterID)
	if err != nil {
		return nil, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	var out []sse.Event
	for _, e := range m.events[min(after, len(m.events)):] {
		if e.GroupID == groupID && len(out) < limit {
			out = append(out, e)
		}
	}
	return out, nil
}

func (m *memoryEventLog) ListRecent(_ context.Context, groupID string, within time.Duration, notBefore time.Time, limit int) ([]sse.Event, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	since := time.Now().Add(-within)
	var out []sse.Event
	for _, e := range m.events {
		if e.GroupID == groupID && e.Time.After(since) && !e.Time.Before(notBefore) && len(out) < limit {
			out = append(out, e)
		}
	}
	return out, nil
}

func (m *memoryEventLog) ListUpTo(_ context.Context, groupID, cursor string, within time.Duration, notBefore time.Time, limit int) ([]sse.Event, error) {
	last, err := strconv.Atoi(cursor)
	if err != nil {
		return nil, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if last < 1 || last > len(m.events) {
		return nil, nil
	}
	since := m.events[last-1].Time.Add(-within)
	var out []sse.Event
	for _, e := range m.events[:last] {
		if e.GroupID == groupID && e.Time.After(since) && !e.Time.Before(notBefore) && len(out) < limit {
			out = append(out, e)
		}
	}
	return out, nil
}

func (m *memoryEventLog) Head(context.Context) (string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return strconv.Itoa(len(m.events)), nil
}

func newReplayServer(t *testing.T, replayLimit int) (*httptest.Server, *sse.Hub) {
	t.Helper()
	hub := sse.New()
	hub.SetStore(&memoryEventLog{})
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService())
	stream := NewSSEHandler(hub, testJWT, userSvc, newTestGroupRepo())
	if replayLimit > 0 {
		stream.replayLimit = replayLimit
	}
	r := chi.NewRouter()
	r.Route("/api/v1", stream.RegisterRoutes)
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)
	return srv, hub
}

// openFrames opens the stream with an optional cursor and returns the
// status and a reader of its frames.
func openFrames(t *testing.T, srv *httptest.Server, groupID uuid.UUID, token, cursor string) (int, *bufio.Reader) {
	t.Helper()
	req, err := http.NewRequest(http.MethodGet, srv.URL+"/api/v1/events?group_id="+groupID.String(), nil)
	require.NoError(t, err)
	req.Header.Set("Authorization", "Bearer "+token)
	if cursor != "" {
		req.Header.Set("Last-Event-ID", cursor)
	}
	resp, err := srv.Client().Do(req)
	require.NoError(t, err)
	t.Cleanup(func() { _ = resp.Body.Close() })
	return resp.StatusCode, bufio.NewReader(resp.Body)
}

// nextFrame reads one frame (up to its blank line), without the newlines.
func nextFrame(t *testing.T, body *bufio.Reader) string {
	t.Helper()
	var lines []string
	for {
		line, err := body.ReadString('\n')
		require.NoError(t, err)
		line = strings.TrimSuffix(line, "\n")
		if line == "" {
			return strings.Join(lines, "\n")
		}
		lines = append(lines, line)
	}
}

// A stream says where the log stands before the household's first event, so
// a client that drops before any event still has a cursor, and a reconnect
// from it replays exactly what the gap missed.
func TestEventStream_HeadIDThenReplayFromIt(t *testing.T) {
	clearTables(t)
	srv, hub := newReplayServer(t, 0)
	admin := createTestUser(t, "stream-head@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	other := uuid.New().String()
	token := generateTestToken(admin.ID)

	hub.Publish(other, sse.Event{Type: "list:item_created", Payload: []byte("{}")})
	code, body := openFrames(t, srv, group.ID, token, "")
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, ": ping", nextFrame(t, body))
	require.Equal(t, "id: 1", nextFrame(t, body), "the head id is a cursor before any event of this household")

	// The gap: two events here, one elsewhere.
	hub.Publish(group.ID.String(), sse.Event{Type: "chore:completed", Payload: []byte("{}")})
	hub.Publish(other, sse.Event{Type: "chore:completed", Payload: []byte("{}")})
	hub.Publish(group.ID.String(), sse.Event{Type: "list:item_updated", Payload: []byte("{}")})

	code, body = openFrames(t, srv, group.ID, token, "1")
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, ": ping", nextFrame(t, body))
	require.Contains(t, nextFrame(t, body), "id: 2\ndata: ")
	require.Contains(t, nextFrame(t, body), "id: 4\ndata: ")
	require.NotEqual(t, "id: 4", nextFrame(t, body), "no head frame after a replay that reached it")
}

// Someone taken out of the household by mistake and put back a moment later
// lives there. A replay that still said "you were removed" sent their app off
// the household, with the news that they no longer live in it: with a cursor
// from before (their phone was away meanwhile) as well as without one.
func TestEventStream_ReplayDoesNotRemoveSomeoneWhoIsBack(t *testing.T) {
	clearTables(t)
	srv, hub := newReplayServer(t, 0)
	back := createTestUser(t, "stream-back@example.com", "Password123!")
	group := newStreamHousehold(t, back)
	token := generateTestToken(back.ID)
	_, err := testDB.Exec(context.Background(),
		`UPDATE group_memberships SET joined_at = NOW() - INTERVAL '1 day' WHERE group_id = $1`, group.ID)
	require.NoError(t, err)
	other := uuid.New().String()

	say := func(kind, user string) {
		hub.Publish(group.ID.String(), sse.Event{Type: kind, Time: time.Now(), Payload: []byte(`{"user_id":"` + user + `"}`)})
	}
	say("group:updated", other)
	say("member:removed", back.ID.String())
	say("member:removed", other)
	say("member:joined", back.ID.String())

	for name, cursor := range map[string]string{"just opened": "", "back online": "1"} {
		t.Run(name, func(t *testing.T) {
			code, body := openFrames(t, srv, group.ID, token, cursor)
			require.Equal(t, http.StatusOK, code)
			var heard []string
			for len(heard) == 0 || !strings.HasPrefix(heard[len(heard)-1], "id: 4") {
				heard = append(heard, nextFrame(t, body))
			}
			all := strings.Join(heard, "\n")
			require.NotContains(t, all, "id: 2\n", "they live here")
			require.Contains(t, all, "id: 3\n", "someone else's going is news")
			require.Contains(t, all, "member:joined")
		})
	}

	// Taken out while this stream was opening: that they do hear, and nothing
	// of the first time, which came just before their cursor.
	say("member:removed", back.ID.String())
	_, body := openFrames(t, srv, group.ID, token, "4")
	require.Equal(t, ": ping", nextFrame(t, body))
	require.Contains(t, nextFrame(t, body), "id: 1\n")
	require.Contains(t, nextFrame(t, body), "id: 3\n")
	last := nextFrame(t, body)
	require.Contains(t, last, "id: 5\n")
	require.Contains(t, last, "member:removed")
}

// An app that opens reads the household's things and opens its stream at the
// same moment, on different connections. What a housemate did between one of
// those reads and the stream joining would reach it by neither, so a stream
// without a cursor starts with the household's last moments: not with older
// news, another household's, or what happened before the person moved in.
func TestEventStream_OpensWithWhatTheHouseholdJustDid(t *testing.T) {
	clearTables(t)
	srv, hub := newReplayServer(t, 0)
	admin := createTestUser(t, "stream-opening@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	token := generateTestToken(admin.ID)
	now := time.Now()

	hub.Publish(group.ID.String(), sse.Event{Type: "expense:deleted", Time: now.Add(-time.Hour), Payload: []byte(`{"id":"long-ago"}`)})
	hub.Publish(uuid.New().String(), sse.Event{Type: "expense:deleted", Time: now, Payload: []byte(`{"id":"next-door"}`)})
	hub.Publish(group.ID.String(), sse.Event{Type: "expense:deleted", Time: now, Payload: []byte(`{"id":"just-now"}`)})

	code, body := openFrames(t, srv, group.ID, token, "")
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, ": ping", nextFrame(t, body))
	first := nextFrame(t, body)
	require.Contains(t, first, "id: 3\n", "the stream starts with what the household did a moment ago")
	require.Contains(t, first, "just-now")

	// From before they moved in: never, however recent.
	_, err := testDB.Exec(context.Background(),
		`UPDATE group_memberships SET joined_at = NOW() + INTERVAL '1 minute' WHERE group_id = $1 AND user_id = $2`, group.ID, admin.ID)
	require.NoError(t, err)
	code, body = openFrames(t, srv, group.ID, token, "")
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, ": ping", nextFrame(t, body))
	require.Equal(t, "id: 3", nextFrame(t, body), "only where the log stands")
}

// Two servers' events can reach an app in the wrong order: it heard the later
// one, its connection ended, and the cursor it comes back with is past the one
// it never heard. That one is replayed, too; nothing older is.
func TestEventStream_ReplaysWhatTheCursorMayHavePassed(t *testing.T) {
	clearTables(t)
	srv, hub := newReplayServer(t, 0)
	admin := createTestUser(t, "stream-overtaken@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	token := generateTestToken(admin.ID)
	now := time.Now().Add(time.Hour) // They live there for an hour by then.

	hub.Publish(group.ID.String(), sse.Event{Type: "list:item_created", Time: now.Add(-time.Minute), Payload: []byte(`{"id":"long-heard"}`)})
	hub.Publish(group.ID.String(), sse.Event{Type: "member:joined", Time: now.Add(-20 * time.Millisecond), Payload: []byte(`{"id":"moved-in"}`)})
	hub.Publish(group.ID.String(), sse.Event{Type: "list:item_created", Time: now.Add(-15 * time.Millisecond), Payload: []byte(`{"id":"overtaken"}`)})
	hub.Publish(group.ID.String(), sse.Event{Type: "settlement:created", Time: now, Payload: []byte(`{"id":"heard"}`)})
	hub.Publish(group.ID.String(), sse.Event{Type: "member:left", Time: now, Payload: []byte(`{"id":"missed"}`)})

	open := func(app string) *bufio.Reader {
		req, err := http.NewRequest(http.MethodGet, srv.URL+"/api/v1/events?group_id="+group.ID.String(), nil)
		require.NoError(t, err)
		req.Header.Set("Authorization", "Bearer "+token)
		req.Header.Set("Last-Event-ID", "4")
		if app != "" {
			req.Header.Set(listOpsClientHeader, app)
		}
		resp, err := srv.Client().Do(req)
		require.NoError(t, err)
		t.Cleanup(func() { _ = resp.Body.Close() })
		require.Equal(t, http.StatusOK, resp.StatusCode)
		body := bufio.NewReader(resp.Body)
		require.Equal(t, ": ping", nextFrame(t, body))
		return body
	}
	body := open(uuid.NewString())
	require.Contains(t, nextFrame(t, body), "id: 2\n")
	require.Contains(t, nextFrame(t, body), "id: 3\n", "the event the cursor passed")
	require.Contains(t, nextFrame(t, body), "id: 5\n", "then the ones after the cursor")

	// An older app cannot leave out what it heard: it would say again that
	// somebody joined.
	body = open("")
	require.Contains(t, nextFrame(t, body), "id: 3\n", "the event the cursor passed")
	require.Contains(t, nextFrame(t, body), "id: 5\n")
}

// A gap longer than one replay is not sent in part: the client is told to
// start over instead of silently losing the rest.
func TestEventStream_ReplayOverLimitAsksForReset(t *testing.T) {
	clearTables(t)
	srv, hub := newReplayServer(t, 2)
	admin := createTestUser(t, "stream-reset@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	token := generateTestToken(admin.ID)
	for range 3 {
		hub.Publish(group.ID.String(), sse.Event{Type: "expense:created", Payload: []byte("{}")})
	}

	code, _ := openFrames(t, srv, group.ID, token, "0")
	require.Equal(t, http.StatusConflict, code)

	code, body := openFrames(t, srv, group.ID, token, "1")
	require.Equal(t, http.StatusOK, code, "two missed events fit one replay")
	require.Equal(t, ": ping", nextFrame(t, body))
	require.Contains(t, nextFrame(t, body), "id: 2\n")
}

// Someone who left and came back reconnects with a cursor from before they
// left. What the household did while they were gone was not theirs to
// hear: the stream never replays it.
func TestEventStream_RejoinerIsNotReplayedWhatHappenedWhileAway(t *testing.T) {
	clearTables(t)
	srv, hub := newReplayServer(t, 0)
	admin := createTestUser(t, "stream-rejoin@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	token := generateTestToken(admin.ID)
	var joined time.Time
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT joined_at FROM group_memberships WHERE group_id = $1 AND user_id = $2`, group.ID, admin.ID).Scan(&joined))

	hub.Publish(group.ID.String(), sse.Event{Type: "list:item_created", Time: joined.Add(-time.Hour), Payload: []byte(`{"name":"while-away"}`)})
	hub.Publish(group.ID.String(), sse.Event{Type: "list:item_created", Time: joined.Add(time.Second), Payload: []byte(`{"name":"since-back"}`)})

	code, body := openFrames(t, srv, group.ID, token, "0")
	if code == http.StatusOK {
		require.Equal(t, ": ping", nextFrame(t, body))
		require.NotContains(t, nextFrame(t, body), "while-away", "an event from before they rejoined was replayed")
	}
}
