package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"sort"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/scaledata"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The houses harness (plans/064, D-55) measures what grows with the number of
// people in a household: a 40-person co-living house, a 120-person student
// hall and a 300-person house, each two years in with people coming and
// going all the time.
//
//	MITLIST_SCALE=1 go test -run TestScaleHouses -count=1 -v ./internal/api/handlers/
//
// MITLIST_SCALE_N, MITLIST_SCALE_ONLY and MITLIST_SCALE_RESEED work as in
// TestScaleHarness; MITLIST_SCALE_HOUSES_OUT is the JSON report path.

// seedScaleHouses seeds the big households beside the harness's own unless
// they are already there.
func seedScaleHouses(t *testing.T) {
	ctx := context.Background()
	conn, err := testDB.Acquire(ctx)
	require.NoError(t, err)
	defer conn.Release()
	for _, h := range scaledata.Houses {
		var seeded bool
		require.NoError(t, conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM groups WHERE id = $1)", h.ID()).Scan(&seeded))
		if seeded && os.Getenv("MITLIST_SCALE_RESEED") != "1" {
			continue
		}
		if seeded {
			_, err := conn.Exec(ctx, "DELETE FROM groups WHERE id = $1", h.ID())
			require.NoError(t, err)
			_, err = conn.Exec(ctx, "DELETE FROM users WHERE email LIKE $1", fmt.Sprintf("house%d-%%", h.N))
			require.NoError(t, err)
		}
		tx, err := conn.Begin(ctx)
		require.NoError(t, err)
		start := time.Now()
		for _, stmt := range h.SeedSQL() {
			if _, err := tx.Exec(ctx, stmt); err != nil {
				_ = tx.Rollback(ctx)
				require.NoError(t, err, "seed %s: %.160s", h.Key, stmt)
			}
		}
		require.NoError(t, tx.Commit(ctx))
		t.Logf("scale: seeded %s in %s", h.Key, time.Since(start).Round(time.Millisecond))
	}
	_, err = conn.Exec(ctx, "ANALYZE")
	require.NoError(t, err)
}

// houseEndpoints are the requests that list or fan out to a household's
// people, sent as the app sends them, by the person who runs the house.
func houseEndpoints(h scaledata.House, now time.Time, everyone []uuid.UUID) []scaleEndpoint {
	gid := h.ID().String()
	loc, _ := time.LoadLocation("Europe/Berlin")
	local := now.In(loc)
	monthStart := time.Date(local.Year(), local.Month(), 1, 0, 0, 0, 0, loc)
	cal := url.Values{"group_id": {gid}, "from": {monthStart.Format(time.RFC3339)}, "to": {monthStart.AddDate(0, 1, 0).Format(time.RFC3339)}, "include": {"external"}}
	p := h.Key + " "
	return []scaleEndpoint{
		{name: p + "GET /groups/{id}/members", method: "GET", path: "/groups/" + gid + "/members?include_former=true"},
		{name: p + "GET /groups/{id}", method: "GET", path: "/groups/" + gid},
		{name: p + "GET /groups/{id}/home", method: "GET", path: "/groups/" + gid + "/home?date=" + local.Format("2006-01-02")},
		{name: p + "GET /activity", method: "GET", path: "/activity?group_id=" + gid + "&limit=50"},
		{name: p + "GET /finance/summary", method: "GET", path: "/finance/summary?group_id=" + gid},
		{name: p + "GET /finance/settlements", method: "GET", path: "/finance/settlements?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "GET /expenses", method: "GET", path: "/expenses?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "POST /expenses everyone", method: "POST", path: "/expenses", body: func(int) any { return houseExpense(h, everyone, 120000) }},
		{name: p + "GET /chores/current", method: "GET", path: "/chores/current?group_id=" + gid + "&limit=100&offset=0&due_soon_days=7"},
		{name: p + "GET /chores", method: "GET", path: "/chores?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "GET /chores/load", method: "GET", path: "/chores/load?group_id=" + gid + "&days=30"},
		{name: p + "GET /calendar month", method: "GET", path: "/calendar?" + cal.Encode()},
		{name: p + "GET /widget/snapshot", method: "GET", path: "/widget/snapshot"},
		{name: p + "GET /groups/{id}/weekly-summary", method: "GET", path: "/groups/" + gid + "/weekly-summary?tz=Europe%2FBerlin"},
		{name: p + "POST /groups/{id}/members invite", method: "POST", path: "/groups/" + gid + "/members", body: func(int) any { return map[string]any{} }},
		{name: p + "GET /groups/invites/{code}", method: "GET", path: "/groups/invites/HOUSE" + strconv.Itoa(h.N)},
		{name: p + "GET /lists", method: "GET", path: "/lists?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "GET /notifications", method: "GET", path: "/notifications?limit=50&offset=0"},
	}
}

// houseExpense is an expense the house's first person paid, split equally
// between the people given, as the app sends it.
func houseExpense(h scaledata.House, between []uuid.UUID, amount int64) map[string]any {
	splits := make([]map[string]any, len(between))
	for i, id := range between {
		splits[i] = map[string]any{"user_id": id}
	}
	return map[string]any{
		"group_id": h.ID(), "payer_id": h.Person(1), "amount": amount, "description": "harness split",
		"category": "utilities", "currency": "EUR", "date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal", "splits": splits,
	}
}

func TestScaleHouses(t *testing.T) {
	if os.Getenv("MITLIST_SCALE") != "1" {
		t.Skip("set MITLIST_SCALE=1 to run the scale harness")
	}
	if testDB == nil {
		t.Skip("test database not connected")
	}
	seedScaleData(t)
	seedScaleHouses(t)
	ctx := context.Background()
	n := 21
	if v, err := strconv.Atoi(os.Getenv("MITLIST_SCALE_N")); err == nil && v > 0 {
		n = v
	}
	tr := &scaleTracer{}
	router, cnt := scaleRouter(t, tr)

	var endpoints []scaleEndpoint
	tokens := map[string]string{}
	for _, h := range scaledata.Houses {
		_, err := testDB.Exec(ctx, "DELETE FROM expenses WHERE group_id = $1 AND description = 'harness split'", h.ID())
		require.NoError(t, err)
		_, err = testDB.Exec(ctx, "DELETE FROM group_invites WHERE group_id = $1 AND code NOT LIKE 'H%'", h.ID())
		require.NoError(t, err)
		everyone := houseMembers(t, h)
		t.Logf("scale: %s: %d people living there, %d who left", h.Key, len(everyone), houseFormerCount(t, h))
		access, _, err := cnt.JWT().GenerateTokenPair(h.Person(1).String(), nil)
		require.NoError(t, err)
		tokens[h.Key] = access
		for _, ep := range houseEndpoints(h, time.Now(), everyone) {
			tokens[ep.name] = access
			endpoints = append(endpoints, ep)
		}
	}
	results := runScale(t, router, tr, filterScale(endpoints), n, func(ep scaleEndpoint, round int) *http.Request {
		var body any
		if ep.body != nil {
			body = ep.body(round)
		}
		return buildRequest(t, ep.method, "/api/v1"+ep.path, body, tokens[ep.name])
	})
	reportScale(t, results, n, os.Getenv("MITLIST_SCALE_HOUSES_OUT"))

	if os.Getenv("MITLIST_SCALE_ONLY") == "" {
		for _, h := range scaledata.Houses {
			reportHouseFanOut(t, router, cnt, h, tokens[h.Key])
		}
	}
}

// houseMembers lists the people living in the house now.
func houseMembers(t *testing.T, h scaledata.House) []uuid.UUID {
	rows, err := testDB.Query(context.Background(), "SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL ORDER BY user_id", h.ID())
	require.NoError(t, err)
	defer rows.Close()
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		require.NoError(t, rows.Scan(&id))
		ids = append(ids, id)
	}
	require.NoError(t, rows.Err())
	return ids
}

func houseFormerCount(t *testing.T, h scaledata.House) int {
	var n int
	require.NoError(t, testDB.QueryRow(context.Background(), "SELECT count(*) FROM group_memberships WHERE group_id = $1 AND left_at IS NOT NULL", h.ID()).Scan(&n))
	return n
}

// reportHouseFanOut sends one of each household write with every person's
// stream open (the worst case: everyone has the app in front of them), runs
// the notification digests, and logs what each write reached: SSE frames and
// bytes delivered to the household's streams, and inbox rows (one per
// notified person, each also a push when their preferences allow). Then the
// notifications a person gets in a week at the rate of the house's last
// seven days.
func reportHouseFanOut(t *testing.T, router http.Handler, cnt *container.Container, h scaledata.House, token string) {
	ctx := context.Background()
	gid := h.ID()
	hub := cnt.SSEHub()
	everyone := houseMembers(t, h)
	// MITLIST_SCALE_PRESENCE=delta opens every stream as the app does since
	// it asks for presence deltas; unset, as older apps do.
	opts := sse.SubscribeOptions{PresenceDelta: os.Getenv("MITLIST_SCALE_PRESENCE") == "delta"}
	chans := make([]chan []byte, len(everyone))
	for i, id := range everyone {
		chans[i] = hub.SubscribeWith(gid.String(), id.String(), opts)
	}
	defer func() {
		for _, ch := range chans {
			hub.Unsubscribe(gid.String(), ch)
		}
	}()
	drain := func() (frames, bytes int) {
		time.Sleep(50 * time.Millisecond)
		for _, ch := range chans {
			for empty := false; !empty; {
				select {
				case b := <-ch:
					frames++
					bytes += len(b)
				default:
					empty = true
				}
			}
		}
		return frames, bytes
	}
	digests := []interface{ RunAt(time.Time) }{
		jobs.NewActivityNotificationDigest(testDB, cnt.NotificationService(), logger.New("test")),
		jobs.NewListNotificationDigest(testDB, cnt.NotificationService(), logger.New("test")),
	}
	notified := func(since time.Time) int {
		for _, table := range []string{"activity_notification_batches", "list_notification_batches"} {
			_, err := testDB.Exec(ctx, "UPDATE "+table+" SET deliver_after = now() - interval '1 second' WHERE group_id = $1", gid)
			require.NoError(t, err)
		}
		for _, d := range digests {
			d.RunAt(noonTomorrow()) // not in the household's quiet night hours
		}
		var n int
		require.NoError(t, testDB.QueryRow(ctx, "SELECT count(*) FROM notifications WHERE group_id = $1 AND created_at >= $2", gid, since).Scan(&n))
		return n
	}
	send := func(method, path string, body any) {
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, buildRequest(t, method, "/api/v1"+path, body, token))
		require.Truef(t, rec.Code >= 200 && rec.Code < 300, "%s %s: %d %s", method, path, rec.Code, rec.Body.String())
	}
	var others []uuid.UUID
	for _, id := range everyone {
		if id != h.Person(1) {
			others = append(others, id)
		}
	}
	list := scaleID(3, h.N*1000+1).String()
	var chore string
	require.NoError(t, testDB.QueryRow(ctx, "SELECT c.id::text FROM chores c JOIN chore_assignments a ON a.chore_id = c.id AND a.status = 'pending' WHERE c.group_id = $1 ORDER BY c.id LIMIT 1", gid).Scan(&chore))

	actions := []struct {
		name string
		do   func()
	}{
		{"expense, 3 people", func() {
			send("POST", "/expenses", houseExpense(h, []uuid.UUID{h.Person(1), others[0], others[1]}, 3000))
		}},
		{"expense, everyone", func() { send("POST", "/expenses", houseExpense(h, everyone, 120000)) }},
		{"4 list items, one visit", func() {
			for i := 0; i < 4; i++ {
				send("POST", "/lists/"+list+"/items", map[string]any{"name": fmt.Sprintf("fanout %d", i), "quantity": 1})
			}
		}},
		{"chore done", func() { send("POST", "/chores/"+chore+"/complete", map[string]any{}) }},
		{"pinwall note", func() {
			send("POST", "/pinwall/posts", map[string]any{"group_id": gid, "content": "Fan-out note"})
		}},
		{"settlement", func() {
			send("POST", "/finance/settlements", map[string]any{"group_id": gid, "from_user_id": h.Person(1), "to_user_id": others[0], "amount": 500})
		}},
		{"presence (one app closes)", func() {
			hub.Unsubscribe(gid.String(), chans[0])
			chans[0] = make(chan []byte)
			hub.BroadcastPresence(gid.String())
		}},
		{"presence (one app opens)", func() {
			chans[0] = hub.SubscribeWith(gid.String(), everyone[0].String(), opts)
			hub.BroadcastPresence(gid.String())
		}},
	}
	var b strings.Builder
	fmt.Fprintf(&b, "\n%s, %d streams open: what one write reaches\n%-28s %8s %10s %9s\n", h.Key, len(chans), "action", "frames", "sse-bytes", "notified")
	notified(time.Now())                // send what the measured requests left queued, so each action is counted alone
	hub.BroadcastPresence(gid.String()) // what the handler does on every connect
	drain()
	for _, a := range actions {
		since := time.Now()
		a.do()
		frames, bytes := drain()
		fmt.Fprintf(&b, "%-28s %8d %10d %9d\n", a.name, frames, bytes, notified(since))
		drain()
	}
	b.WriteString(houseWeeklyNotifications(t, h, len(everyone)))
	t.Log(b.String())

	_, err := testDB.Exec(ctx, "DELETE FROM expenses WHERE group_id = $1 AND description = 'harness split'", gid)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, "DELETE FROM list_items WHERE list_id = $1 AND name LIKE 'fanout %'", scaleID(3, h.N*1000+1))
	require.NoError(t, err)
}

// houseWeeklyNotifications counts what the house's last seven days send each
// person under the dispatch rules: every expense and every list-adding visit
// (four items a visit) notifies everyone but its author, a chore turn reminds
// its holder twice (the day before and the day), a pinwall reminder and the
// weekly digest reach everyone, a settlement its counterparty. It counts
// expenses both ways: to everyone (today) and to the people in each one.
func houseWeeklyNotifications(t *testing.T, h scaledata.House, people int) string {
	ctx := context.Background()
	var expenses, expenseParticipants, items, turns, reminders, settlements int
	require.NoError(t, testDB.QueryRow(ctx, `
		SELECT (SELECT count(*) FROM expenses WHERE group_id = $1 AND date >= now() - interval '7 days' AND description <> 'harness split'),
		       (SELECT count(*) FROM splits s JOIN expenses e ON e.id = s.expense_id WHERE e.group_id = $1 AND e.date >= now() - interval '7 days' AND e.description <> 'harness split' AND s.user_id <> e.payer_id),
		       (SELECT count(*) FROM list_items li JOIN lists l ON l.id = li.list_id WHERE l.group_id = $1 AND li.created_at >= now() - interval '7 days' AND li.name NOT LIKE 'fanout %'),
		       (SELECT count(*) FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE c.group_id = $1 AND a.due_date >= now() - interval '7 days' AND a.due_date < now()),
		       (SELECT count(*) FROM pinwall_posts WHERE group_id = $1 AND remind_at >= now() - interval '7 days' AND remind_at < now()),
		       (SELECT count(*) FROM settlements WHERE group_id = $1 AND created_at >= now() - interval '7 days')`, h.ID()).
		Scan(&expenses, &expenseParticipants, &items, &turns, &reminders, &settlements))
	visits := (items + 3) / 4
	others := float64(people-1) / float64(people)
	perPerson := map[string]float64{
		"expenses, to everyone":     float64(expenses) * others,
		"expenses, to participants": float64(expenseParticipants) / float64(people),
		"list visits":               float64(visits) * others,
		"chore reminders":           2 * float64(turns) / float64(people),
		"pinwall reminders":         float64(reminders),
		"settlement requests":       float64(settlements) / float64(people),
		"weekly digest":             1,
	}
	keys := make([]string, 0, len(perPerson))
	for k := range perPerson {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b strings.Builder
	fmt.Fprintf(&b, "%s, last 7 days: %d expenses, %d list items (%d visits), %d chore turns, %d pinwall reminders, %d settlements\nnotifications per person per week:\n", h.Key, expenses, items, visits, turns, reminders, settlements)
	var toEveryone, toParticipants float64
	for _, k := range keys {
		fmt.Fprintf(&b, "  %-28s %6.1f\n", k, perPerson[k])
		if k != "expenses, to participants" {
			toEveryone += perPerson[k]
		}
		if k != "expenses, to everyone" {
			toParticipants += perPerson[k]
		}
	}
	fmt.Fprintf(&b, "  total with expenses to everyone %.1f, to participants %.1f\n", toEveryone, toParticipants)
	raw, _ := json.Marshal(perPerson)
	t.Logf("scale: weekly %s %s", h.Key, raw)
	return b.String()
}
