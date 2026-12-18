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

func (m *memoryEventLog) Head(context.Context) (string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return strconv.Itoa(len(m.events)), nil
}

func newReplayServer(t *testing.T, replayLimit int) (*httptest.Server, *sse.Hub) {
	t.Helper()
	hub := sse.New()
	hub.SetStore(&memoryEventLog{})
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), &captureMailService{})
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
