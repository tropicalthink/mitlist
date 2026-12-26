package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/safego"
)

// What an open app is told about the lists, and what it is told when it asks
// (contracts/live): these tests hold the server's side over real streams.

const v1Prefix = "/api/v1"

type liveEvent struct {
	ID       string            `json:"-"`
	Type     string            `json:"type"`
	Payload  map[string]string `json:"payload"`
	Contents *struct {
		Items []map[string]any `json:"items"`
		Gone  []map[string]any `json:"gone"`
		Lists []map[string]any `json:"lists"`
	} `json:"contents"`
	raw string
}

type ear struct {
	t      *testing.T
	events chan liveEvent
	status int
	from   string // the event it hears from
	stop   func()
}

// listen opens a real event stream of household g, and hears what happens from
// now on, or after since. A stream starts a few moments before that; an app
// leaves out what it heard, and so does this. (Only the first one of a test can
// go without since: it waits until nothing is on its way, and a stream is.)
func (s *apiServer) listen(t *testing.T, web *httptest.Server, g, token, app, since string) *ear {
	t.Helper()
	known, _ := strconv.ParseInt(since, 10, 64)
	if since == "" {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		require.True(t, safego.Wait(ctx), "the news of earlier requests was not saved in 30 s")
		require.NoError(t, s.pool.QueryRow(context.Background(), "SELECT COALESCE(MAX(id), 0) FROM sse_events").Scan(&known))
	}
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	req, err := http.NewRequestWithContext(ctx, "GET", web.URL+v1Prefix+"/events?presence=delta&group_id="+g, nil)
	require.NoError(t, err)
	req.Header.Set("Authorization", "Bearer "+token)
	if app != "" {
		req.Header.Set("X-Mitlist-Client-Id", app)
	}
	if since != "" {
		req.Header.Set("Last-Event-ID", since)
	}
	res, err := web.Client().Do(req)
	require.NoError(t, err)
	e := &ear{t: t, events: make(chan liveEvent, 1000), status: res.StatusCode, stop: cancel, from: strconv.FormatInt(known, 10)}
	opened := make(chan struct{})
	go func() {
		defer res.Body.Close()
		defer close(e.events)
		lines := bufio.NewScanner(res.Body)
		lines.Buffer(nil, 4<<20)
		var id string
		first := true
		for lines.Scan() {
			line := lines.Text()
			if first {
				first = false
				close(opened)
			}
			if rest, ok := strings.CutPrefix(line, "id: "); ok {
				id = rest
			}
			if rest, ok := strings.CutPrefix(line, "data: "); ok {
				if at, err := strconv.ParseInt(id, 10, 64); err == nil && at <= known {
					continue
				}
				ev := liveEvent{ID: id, raw: rest}
				if json.Unmarshal([]byte(rest), &ev) == nil && strings.HasPrefix(ev.Type, "list:") {
					e.events <- ev
				}
			}
		}
	}()
	if res.StatusCode == http.StatusOK {
		select {
		case <-opened:
		case <-time.After(5 * time.Second):
			t.Fatal("the stream never opened")
		}
	}
	return e
}

func (e *ear) next() liveEvent {
	e.t.Helper()
	select {
	case ev, ok := <-e.events:
		require.True(e.t, ok, "the stream ended")
		return ev
	case <-time.After(5 * time.Second):
		e.t.Fatal("no event came")
	}
	return liveEvent{}
}

func (e *ear) silent() {
	e.t.Helper()
	select {
	case ev, ok := <-e.events:
		if ok {
			e.t.Fatalf("heard %s", ev.raw)
		}
	case <-time.After(400 * time.Millisecond):
	}
}

// doAs is s.do from the app named app.
func (s *apiServer) doAs(app, method, path string, body any, token string) reply {
	raw, err := json.Marshal(body)
	require.NoError(s.t, err)
	req := httptest.NewRequest(method, v1Prefix+path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("X-Mitlist-Client-Id", app)
	s.n++
	req.RemoteAddr = fmt.Sprintf("10.9.%d.%d:4000", (s.n>>8)&255, s.n&255)
	req.Header.Set("Idempotency-Key", fmt.Sprintf("live-%d-%d", s.n, time.Now().UnixNano()))
	rec := httptest.NewRecorder()
	s.handler.ServeHTTP(rec, req)
	require.Less(s.t, rec.Code, 300, "%s %s: %s", method, path, rec.Body)
	return reply{rec.Code, rec.Body.Bytes()}
}

type syncAnswer struct {
	Lists []struct {
		ID        string            `json:"id"`
		ItemCount *int              `json:"item_count"`
		Items     *[]map[string]any `json:"items"`
		Later     bool              `json:"later"`
	} `json:"lists"`
}

func tagOf(item map[string]any) int64 { return int64(item["tag"].(float64)) }

func sumOf(items []map[string]any) int64 {
	var sum int64
	for _, item := range items {
		sum = (sum + tagOf(item)) % (1 << 52)
	}
	return sum
}

func (s *apiServer) sync(t *testing.T, g, token string, held ...int64) syncAnswer {
	t.Helper()
	sums := make([]string, len(held))
	for i, sum := range held {
		sums[i] = strconv.FormatInt(sum, 36)
	}
	r := s.do("GET", v1Prefix+"/lists/sync?group_id="+g+"&held="+strings.Join(sums, ","), nil, token)
	require.Equal(t, 200, r.status, string(r.body))
	var out syncAnswer
	require.NoError(t, json.Unmarshal(r.body, &out))
	return out
}

func (s *apiServer) itemsOf(t *testing.T, list, token string) []map[string]any {
	t.Helper()
	r := s.do("GET", v1Prefix+"/lists/"+list+"/items?limit=500", nil, token)
	require.Equal(t, 200, r.status, string(r.body))
	var out struct{ Items []map[string]any }
	if json.Unmarshal(r.body, &out.Items) != nil {
		require.NoError(t, json.Unmarshal(r.body, &out))
	}
	return out.Items
}

func only(t *testing.T, items []map[string]any) map[string]any {
	t.Helper()
	require.Len(t, items, 1)
	return items[0]
}

// A housemate's change arrives as what it is: the line as the list's own read
// gives it. Before, the event named the line and every open app read the list
// and all the lists again for each tick.
func TestALiveEventCarriesWhatChanged(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Live")
	web := httptest.NewServer(s.handler)
	t.Cleanup(web.Close)
	g := h.ids["group"]
	hears := s.listen(t, web, g, h.memTk, "app-member", "")

	list := idOf(t, s.doAs("app-owner", "POST", "/lists", map[string]any{"group_id": g, "name": "Party", "type": "shopping"}, h.ownerTok), "list")
	made := hears.next()
	require.Equal(t, "list:created", made.Type)
	require.NotNil(t, made.Contents)
	assert.Equal(t, "Party", only(t, made.Contents.Lists)["name"])
	assert.EqualValues(t, 0, only(t, made.Contents.Lists)["item_count"])

	add := func(name string) string {
		return idOf(t, s.doAs("app-owner", "POST", "/lists/"+list+"/items", map[string]any{"name": name, "quantity": 1, "unit": "", "note": ""}, h.ownerTok), "item")
	}
	milk := add("Milk")
	ev := hears.next()
	require.NotNil(t, ev.Contents)
	assert.Equal(t, only(t, s.itemsOf(t, list, h.memTk)), only(t, ev.Contents.Items), "the line as its list's read gives it")

	s.doAs("app-owner", "PATCH", "/lists/"+list+"/items/"+milk, map[string]any{"checked": true}, h.ownerTok)
	line := only(t, hears.next().Contents.Items)
	assert.Equal(t, true, line["checked"])
	assert.Equal(t, h.owner.String(), line["checked_by"], "whose ink it is")

	bread := add("Bread")
	hears.next()
	s.doAs("app-owner", "POST", "/lists/"+list+"/reorder", map[string]any{"item_ids": []string{bread, milk}}, h.ownerTok)
	ev = hears.next()
	require.Equal(t, "list:items_reordered", ev.Type)
	require.Len(t, ev.Contents.Items, 2)
	for _, item := range ev.Contents.Items {
		assert.EqualValues(t, map[any]int{bread: 0, milk: 1}[item["id"]], item["position"])
	}

	s.doAs("app-owner", "POST", "/lists/"+list+"/items/clear", map[string]any{"only_checked": true}, h.ownerTok)
	ev = hears.next()
	require.Equal(t, "list:items_cleared", ev.Type)
	assert.Empty(t, ev.Contents.Items)
	assert.Equal(t, milk, only(t, ev.Contents.Gone)["id"])
	assert.NotEmpty(t, ev.Contents.Gone[0]["updated_at"])
	s.doAs("app-owner", "POST", "/lists/"+list+"/items/"+milk+"/restore", nil, h.ownerTok)
	assert.Equal(t, milk, only(t, hears.next().Contents.Items)["id"])

	// A visit's ops at once: a line several of them are about is told once,
	// as it ended, and never as it was in between.
	op := func(n int, method, path string, body map[string]any) map[string]any {
		return map[string]any{"method": method, "path": "/lists/" + list + path, "idempotency_key": fmt.Sprintf("live-op-%s-%d", list, n), "body": body}
	}
	s.doAs("app-owner", "POST", "/lists/ops", map[string]any{"ops": []any{
		op(1, "PATCH", "/items/"+bread, map[string]any{"checked": true}),
		op(2, "PATCH", "/items/"+milk, map[string]any{"name": "Oat milk"}),
		op(3, "PATCH", "/items/"+bread, map[string]any{"checked": false}),
	}}, h.ownerTok)
	told := map[any][]any{}
	for range 3 {
		ev := hears.next()
		require.NotNil(t, ev.Contents)
		for _, item := range ev.Contents.Items {
			told[item["id"]] = append(told[item["id"]], item["checked"], item["name"])
		}
	}
	assert.Equal(t, map[any][]any{bread: {false, "Bread"}, milk: {true, "Oat milk"}}, told)

	s.doAs("app-owner", "PATCH", "/lists/"+list, map[string]any{"name": "Big party"}, h.ownerTok)
	renamed := only(t, hears.next().Contents.Lists)
	assert.Equal(t, "Big party", renamed["name"])
	assert.EqualValues(t, 2, renamed["item_count"])
	s.doAs("app-owner", "POST", "/lists/"+list+"/archive", nil, h.ownerTok)
	assert.NotNil(t, only(t, hears.next().Contents.Lists)["archived_at"])

	// The log keeps who changed which line, not what people wrote.
	var kept string
	require.NoError(t, s.pool.QueryRow(context.Background(), "SELECT string_agg(payload::text, ' ') FROM sse_events WHERE group_id = $1", g).Scan(&kept))
	assert.NotContains(t, kept, "Oat milk")
}

// Someone who was away hears what happened since, as it is now.
func TestAReplayCarriesTheLinesAsTheyAreNow(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Gap")
	web := httptest.NewServer(s.handler)
	t.Cleanup(web.Close)
	g, list := h.ids["group"], h.ids["list"]
	before := s.listen(t, web, g, h.memTk, "app-member", "")
	add := func(name string) string {
		return idOf(t, s.doAs("app-owner", "POST", "/lists/"+list+"/items", map[string]any{"name": name, "quantity": 1, "unit": "", "note": ""}, h.ownerTok), "item")
	}
	add("Eggs")
	cursor := before.next().ID
	require.NotEmpty(t, cursor)
	before.stop()

	kept, dropped := add("Rice"), add("Salt")
	s.doAs("app-owner", "PATCH", "/lists/"+list+"/items/"+kept, map[string]any{"checked": true}, h.ownerTok)
	s.doAs("app-owner", "DELETE", "/lists/"+list+"/items/"+dropped, nil, h.ownerTok)

	after := s.listen(t, web, g, h.memTk, "app-member", cursor)
	var items, gone []map[string]any
	for range 4 {
		ev := after.next()
		require.NotNil(t, ev.Contents, ev.raw)
		items, gone = append(items, ev.Contents.Items...), append(gone, ev.Contents.Gone...)
	}
	assert.Equal(t, true, only(t, items)["checked"])
	assert.Equal(t, dropped, only(t, gone)["id"])
}

// A connection hears that something changed and asks with the rights it has;
// what the event is about never comes with it, live or replayed. A person who
// was removed hears nothing at all.
func TestContentsReachOnlyWhoLivesThere(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Mine")
	web := httptest.NewServer(s.handler)
	t.Cleanup(web.Close)
	g, list := h.ids["group"], h.ids["list"]
	r := s.do("POST", v1Prefix+"/auth/integration-credentials", map[string]any{"name": "HA", "group_ids": []string{g}, "scopes": []string{"read"}}, h.memTk)
	require.Less(t, r.status, 300, string(r.body))
	connection, _ := r.json()["token"].(string)

	person := s.listen(t, web, g, h.memTk, "app-member", "")
	machine := s.listen(t, web, g, connection, "", person.from)
	add := func() {
		s.doAs("app-owner", "POST", "/lists/"+list+"/items", map[string]any{"name": "Secret cake", "quantity": 1, "unit": "", "note": "", "price_cents": 95123}, h.ownerTok)
	}
	add()
	first := person.next()
	require.Contains(t, first.raw, "95123")
	require.Equal(t, 200, machine.status)
	thin := machine.next()
	assert.Equal(t, first.Payload["item_id"], thin.Payload["item_id"])
	assert.NotContains(t, thin.raw, "contents")
	add()
	person.next()
	machine.next()
	again := s.listen(t, web, g, connection, "", first.ID)
	assert.NotContains(t, again.next().raw, "contents")

	r = s.do("DELETE", v1Prefix+"/groups/"+g+"/members/"+h.member.String(), nil, h.ownerTok)
	require.Less(t, r.status, 300, string(r.body))
	add()
	person.silent()
	assert.Equal(t, 403, s.listen(t, web, g, h.memTk, "app-member", first.ID).status)
	assert.Equal(t, 403, s.do("GET", v1Prefix+"/lists/sync?group_id="+g, nil, h.memTk).status)
}

// One read answers all of the household's lists, and only the lines of those
// the app does not hold as they are. Before, opening the app read each list's
// lines one by one, changed or not.
func TestSyncAnswersOnlyTheListsThatChanged(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Sync")
	g, list := h.ids["group"], h.ids["list"]
	empty := idOf(t, s.doAs("a", "POST", "/lists", map[string]any{"group_id": g, "name": "Empty", "type": "todo"}, h.ownerTok), "list")
	held := map[string][]map[string]any{}
	take := func(answer syncAnswer) (sent []string) {
		for _, l := range answer.Lists {
			require.False(t, l.Later)
			if l.Items != nil {
				require.Equal(t, len(*l.Items), *l.ItemCount)
				if len(*l.Items) > 0 {
					sent = append(sent, l.ID)
				}
				held[l.ID] = *l.Items
			}
		}
		return sent
	}
	sums := func() (out []int64) {
		for _, items := range held {
			out = append(out, sumOf(items))
		}
		return out
	}
	require.Contains(t, take(s.sync(t, g, h.memTk)), list)
	require.Contains(t, held, empty, "a list without lines says so")
	require.Equal(t, s.itemsOf(t, list, h.memTk), held[list], "the lines the list's own read gives")
	require.Empty(t, take(s.sync(t, g, h.memTk, sums()...)), "nothing changed, nothing sent")

	ctx := context.Background()
	item := held[list][0]["id"].(string)
	for what, change := range map[string]func(){
		"a tick": func() {
			s.doAs("a", "PATCH", "/lists/"+list+"/items/"+item, map[string]any{"checked": true}, h.ownerTok)
		},
		"another line": func() {
			s.doAs("a", "POST", "/lists/"+list+"/items", map[string]any{"name": "Jam", "quantity": 1, "unit": "", "note": ""}, h.ownerTok)
		},
		"its places": func() {
			_, err := s.pool.Exec(ctx, "UPDATE list_items SET position = position + 1 WHERE list_id = $1", list)
			require.NoError(t, err)
		},
		// What another table's change does to a line, which leaves its time.
		"a link that went": func() {
			_, err := s.pool.Exec(ctx, "UPDATE list_items SET for_chore_id = (SELECT id FROM chores WHERE group_id = $2 LIMIT 1), added_by = NULL WHERE id = $1", item, g)
			require.NoError(t, err)
		},
	} {
		change()
		require.Equal(t, []string{list}, take(s.sync(t, g, h.memTk, sums()...)), what)
		require.Equal(t, s.itemsOf(t, list, h.memTk), held[list], what)
		require.Empty(t, take(s.sync(t, g, h.memTk, sums()...)), what)
	}
	s.doAs("a", "POST", "/lists/"+list+"/items/clear", map[string]any{"only_checked": false}, h.ownerTok)
	take(s.sync(t, g, h.memTk, sums()...))
	require.Empty(t, held[list])
}

// Every change of a line is later than the one before it, whichever way two
// people's requests crossed: an app tells which of two copies is the newer.
func TestALinesTimeOnlyGoesUp(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Time")
	list := h.ids["list"]
	item := s.itemsOf(t, list, h.ownerTok)[0]["id"].(string)
	ctx := context.Background()
	// The clock of a database that took over may be behind the old one's.
	_, err := s.pool.Exec(ctx, "UPDATE list_items SET updated_at = now() + interval '1 minute' WHERE id = $1", item)
	require.NoError(t, err)
	at := func() (at time.Time) {
		require.NoError(t, s.pool.QueryRow(ctx, "SELECT updated_at FROM list_items WHERE id = $1", item).Scan(&at))
		return at
	}
	last := at()
	for _, change := range []struct {
		method, path string
		body         any
	}{
		{"PATCH", "/items/" + item, map[string]any{"checked": true}},
		{"PATCH", "/items/" + item, map[string]any{"note": "x", "checked": false}},
		{"POST", "/items/" + item + "/claim", nil},
		{"POST", "/items/" + item + "/unclaim", nil},
		{"DELETE", "/items/" + item, nil},
		{"POST", "/items/" + item + "/restore", nil},
		{"POST", "/items/clear", map[string]any{"only_checked": false}},
	} {
		s.doAs("a", change.method, "/lists/"+list+change.path, change.body, h.ownerTok)
		require.True(t, at().After(last), "%s %s", change.method, change.path)
		last = at()
	}
}

type readsAnswer struct {
	Answers []struct {
		Status int             `json:"status"`
		ETag   string          `json:"etag"`
		Body   json.RawMessage `json:"body"`
	} `json:"answers"`
}

func (s *apiServer) reads(t *testing.T, token string, reads ...[2]string) readsAnswer {
	t.Helper()
	body := []map[string]string{}
	for _, r := range reads {
		body = append(body, map[string]string{"path": r[0], "etag": r[1]})
	}
	r := s.do("POST", v1Prefix+"/reads", map[string]any{"reads": body}, token)
	require.Equal(t, 200, r.status, string(r.body))
	var out readsAnswer
	require.NoError(t, json.Unmarshal(r.body, &out))
	require.Len(t, out.Answers, len(reads))
	return out
}

// What an app asks as it opens, in one request, is what each request answers
// on its own, and nothing for what it holds already.
func TestReadsAnswerWhatEachReadAnswers(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Open")
	other := s.seed(t, "Other")
	paths := []string{
		"/groups", "/auth/me", "/lists?group_id=" + h.ids["group"], "/groups/" + h.ids["group"] + "/home",
		"/expenses?group_id=" + h.ids["group"], "/chores/current?group_id=" + h.ids["group"], "/oauth/providers",
		"/notifications/unread-count", "/groups/" + h.ids["group"] + "/members",
		"/lists?group_id=" + other.ids["group"], "/lists/" + other.ids["list"] + "/items", "/nowhere", "nowhere", "/lists?group_id=x",
	}
	var ask [][2]string
	for _, p := range paths {
		ask = append(ask, [2]string{p, ""})
	}
	// Someone's last use of the app is written once an hour.
	s.reads(t, h.ownerTok, ask...)
	first := s.reads(t, h.ownerTok, ask...)
	for i, p := range paths[:len(paths)-2] {
		alone := s.do("GET", v1Prefix+p, nil, h.ownerTok)
		assert.Equal(t, alone.status, first.Answers[i].Status, p)
		if alone.status == 200 {
			assert.JSONEq(t, string(alone.body), string(first.Answers[i].Body), p)
			assert.NotEmpty(t, first.Answers[i].ETag, p)
			ask[i][1] = first.Answers[i].ETag
		}
	}
	assert.Equal(t, 400, first.Answers[len(paths)-2].Status)
	assert.Equal(t, 400, first.Answers[len(paths)-1].Status)
	second := s.reads(t, h.ownerTok, ask...)
	for i, p := range paths {
		if ask[i][1] != "" {
			assert.Equal(t, 304, second.Answers[i].Status, p)
			assert.Empty(t, second.Answers[i].Body, p)
		}
	}

	// It only reads, only for someone signed in, and counts as what it does.
	before := len(s.itemsOf(t, h.ids["list"], h.ownerTok))
	s.reads(t, h.ownerTok, [2]string{"/lists/" + h.ids["list"] + "/items/clear", ""}, [2]string{"/reads", ""})
	require.Len(t, s.itemsOf(t, h.ids["list"], h.ownerTok), before)
	require.Equal(t, 401, s.do("POST", v1Prefix+"/reads", map[string]any{"reads": []any{map[string]string{"path": "/groups"}}}, "").status)
	require.Equal(t, 400, s.do("POST", v1Prefix+"/reads", map[string]any{"reads": slices.Repeat([]any{map[string]string{"path": "/groups"}}, 41)}, h.ownerTok).status)
	r := s.do("POST", v1Prefix+"/auth/integration-credentials", map[string]any{"name": "HA", "group_ids": []string{h.ids["group"]}, "scopes": []string{"read", "write"}}, h.ownerTok)
	connection, _ := r.json()["token"].(string)
	require.NotEmpty(t, connection)
	require.Equal(t, 403, s.do("POST", v1Prefix+"/reads", map[string]any{"reads": []any{map[string]string{"path": "/groups"}}}, connection).status)
	middleware.ResetLimit("ratelimit:user:" + h.owner.String())
	spent := 0
	for spent < 2000 {
		if s.do("POST", v1Prefix+"/reads", map[string]any{"reads": slices.Repeat([]any{map[string]string{"path": "/nowhere"}}, 40)}, h.ownerTok).status == 429 {
			break
		}
		spent += 40
	}
	assert.Less(t, spent, 1200)
	middleware.ResetLimit("ratelimit:user:" + h.owner.String())
}

// contracts/live/*.json is what the app's own tests read: real answers of
// this server, with made-up ids and times. UPDATE_LIVE_CONTRACT=1 writes it.
func TestLiveContract(t *testing.T) {
	s := newAPIServer(t)
	h := s.seed(t, "Contract")
	web := httptest.NewServer(s.handler)
	t.Cleanup(web.Close)
	g := h.ids["group"]
	hears := s.listen(t, web, g, h.memTk, "app-member", "")
	var events []json.RawMessage
	var list string
	// Only news of the contract's own list: on a busy machine the last
	// changes of the seed are still on their way to a stream opened after them.
	do := func(method, path string, body any) reply {
		r := s.doAs("app-owner", method, path, body, h.ownerTok)
		if list == "" {
			list = idOf(t, r, "list")
		}
		for {
			ev := hears.next()
			if ev.Payload["list_id"] == list {
				events = append(events, oneOrder(t, []byte(ev.raw)))
				return r
			}
		}
	}
	do("POST", "/lists", map[string]any{"group_id": g, "name": "Groceries", "type": "shopping"})
	milk := idOf(t, do("POST", "/lists/"+list+"/items", map[string]any{"name": "Milk", "quantity": 1, "unit": "l", "note": ""}), "item")
	bread := idOf(t, do("POST", "/lists/"+list+"/items", map[string]any{"name": "Bread", "quantity": 2, "unit": "", "note": "rye", "price_cents": 320}), "item")
	do("PATCH", "/lists/"+list+"/items/"+milk, map[string]any{"checked": true})
	do("POST", "/lists/"+list+"/reorder", map[string]any{"item_ids": []string{bread, milk}})
	synced := s.do("GET", v1Prefix+"/lists/sync?group_id="+g, nil, h.memTk)
	do("POST", "/lists/"+list+"/items/clear", map[string]any{"only_checked": true})
	do("PATCH", "/lists/"+list, map[string]any{"name": "Market"})
	do("POST", "/lists/"+list+"/archive", nil)
	reads := s.do("POST", v1Prefix+"/reads", map[string]any{"reads": []any{
		map[string]string{"path": "/lists/" + list}, map[string]string{"path": "/nowhere"},
	}}, h.memTk)
	etag := regexp.MustCompile(`"etag":"(\\"[0-9a-f]+\\")"`).FindSubmatch(reads.body)
	require.NotNil(t, etag, string(reads.body))
	var same any
	require.NoError(t, json.Unmarshal([]byte(`"`+string(etag[1])+`"`), &same))
	unchanged := s.do("POST", v1Prefix+"/reads", map[string]any{"reads": []any{map[string]any{"path": "/lists/" + list, "etag": same}}}, h.memTk)

	// Only the contract's own list: the household has others.
	var answer struct {
		Lists []map[string]any `json:"lists"`
	}
	require.NoError(t, json.Unmarshal(synced.body, &answer))
	answer.Lists = slices.DeleteFunc(answer.Lists, func(l map[string]any) bool { return l["id"] != list })
	got, err := json.MarshalIndent(map[string]any{
		"about":           "What the server says of a list, live and when asked (cmd/api/live_lists_test.go, UPDATE_LIVE_CONTRACT=1 rewrites it). Ids, times and tags are made up.",
		"events":          events,
		"sync":            answer,
		"reads":           json.RawMessage(reads.body),
		"reads_unchanged": json.RawMessage(unchanged.body),
	}, "", "  ")
	require.NoError(t, err)
	got = append(madeUp(got), '\n')
	const path = "../../../contracts/live/lists_v1.json"
	if os.Getenv("UPDATE_LIVE_CONTRACT") == "1" {
		require.NoError(t, os.WriteFile(path, got, 0o644))
	}
	want, err := os.ReadFile(path)
	require.NoError(t, err)
	require.Equal(t, string(want), string(got), "the app reads this: change both, then UPDATE_LIVE_CONTRACT=1")
}

// oneOrder writes a frame with its keys in one order. A frame sent live has
// Go's order and one replayed from the stored event has jsonb's, and which of
// the two a listener gets depends on how busy the machine is; to the app,
// which reads by key, they are the same frame.
func oneOrder(t *testing.T, frame []byte) json.RawMessage {
	t.Helper()
	d := json.NewDecoder(bytes.NewReader(frame))
	d.UseNumber()
	var v any
	require.NoError(t, d.Decode(&v))
	b, err := json.Marshal(v)
	require.NoError(t, err)
	return b
}

var (
	aUUID   = regexp.MustCompile(`[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`)
	aCursor = regexp.MustCompile(`"id": "\d+"`)
	aTime   = regexp.MustCompile(`\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)`)
	aTag    = regexp.MustCompile(`"tag": \d+`)
	anETag  = regexp.MustCompile(`\\"[0-9a-f]{32}\\"`)
)

// madeUp puts numbered ids, times and tags in place of real ones; times keep
// their order.
func madeUp(b []byte) []byte {
	numbered := func(re *regexp.Regexp, name func(n int) string) {
		seen := map[string]string{}
		b = re.ReplaceAllFunc(b, func(v []byte) []byte {
			if _, ok := seen[string(v)]; !ok {
				seen[string(v)] = name(len(seen) + 1)
			}
			return []byte(seen[string(v)])
		})
	}
	numbered(aCursor, func(n int) string { return fmt.Sprintf(`"id": "%d"`, 100+n) })
	numbered(aUUID, func(n int) string { return fmt.Sprintf("00000000-0000-4000-8000-%012d", n) })
	numbered(aTag, func(n int) string { return fmt.Sprintf(`"tag": %d`, 1000+n) })
	numbered(anETag, func(n int) string { return fmt.Sprintf(`\"%032d\"`, n) })
	times := map[string]time.Time{}
	for _, v := range aTime.FindAll(b, -1) {
		at, _ := time.Parse(time.RFC3339Nano, string(v))
		times[string(v)] = at
	}
	order := make([]string, 0, len(times))
	for v := range times {
		order = append(order, v)
	}
	sort.Slice(order, func(i, j int) bool { return times[order[i]].Before(times[order[j]]) })
	names := map[string]string{}
	for i, v := range order {
		names[v] = time.Date(2026, 12, 1, 12, 0, i, 123456000, time.UTC).Format(time.RFC3339Nano)
	}
	return aTime.ReplaceAllFunc(b, func(v []byte) []byte { return []byte(names[string(v)]) })
}
