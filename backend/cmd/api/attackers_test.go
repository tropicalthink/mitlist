package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/middleware"
)

// What a caller out there tries that the route table alone does not show:
// who they are to the limits, and how much one request may stand for.

// from sends one request as addr, with headers.
func (s *apiServer) from(addr, method, path string, body any, token string, headers map[string]string) reply {
	var raw []byte
	switch b := body.(type) {
	case nil:
	case []byte:
		raw = b
	default:
		var err error
		raw, err = json.Marshal(b)
		require.NoError(s.t, err)
	}
	req := httptest.NewRequest(method, path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	req.RemoteAddr = addr
	rec := httptest.NewRecorder()
	s.handler.ServeHTTP(rec, req)
	return reply{rec.Code, rec.Body.Bytes()}
}

// inNetwork is the n-th address of one IPv6 /64, which a single home
// connection or rented server holds whole.
func inNetwork(network string, n int) string {
	return fmt.Sprintf("[%s:%x:%x:%x:%x]:4000", network, n>>16&0xffff+1, n&0xffff, 0xabc, n+1)
}

// Whoever holds a whole IPv6 network is one caller to every budget kept per
// address: changing the address within it buys nothing.
func TestOneNetworkIsOneCallerToEveryBudget(t *testing.T) {
	s := newAPIServerWith(t, func(cfg *config.Config) {
		cfg.GuestCreateIPHourlyLimit = 3
		cfg.GuestCreateDeviceDailyLimit = 5
		cfg.GuestCreateIPHourlyLimitWithInstall = 50
		cfg.InviteCodeGuessesPerIPHour = 4
		cfg.InviteCodeGuessesPerHour = 1000
	})
	const v1 = "/api/v1"
	_, err := s.pool.Exec(context.Background(), `DELETE FROM auth_login_limits`)
	require.NoError(t, err)

	t.Run("new guests", func(t *testing.T) {
		net := "2001:db9:" + uuid.NewString()[:4] + ":1"
		for i := range 3 {
			r := s.from(inNetwork(net, i), "POST", v1+"/auth/guest", nil, "", nil)
			require.Equal(t, http.StatusCreated, r.status, "guest %d: %s", i, r.body)
		}
		r := s.from(inNetwork(net, 99), "POST", v1+"/auth/guest", nil, "", nil)
		assert.Equal(t, http.StatusTooManyRequests, r.status, "a fourth guest from the same network: %s", r.body)
		other := s.from(inNetwork("2001:db9:"+uuid.NewString()[:4]+":2", 1), "POST", v1+"/auth/guest", nil, "", nil)
		assert.Equal(t, http.StatusCreated, other.status, "another network is another caller: %s", other.body)
	})

	t.Run("requests to the sign-in routes", func(t *testing.T) {
		net := "2001:db9:" + uuid.NewString()[:4] + ":3"
		last := 0
		for i := range 12 {
			last = s.from(inNetwork(net, i), "POST", v1+"/auth/login", map[string]string{
				"email": fmt.Sprintf("nobody-%d-%s@example.com", i, uuid.NewString()[:6]), "password": "wrong-password-1",
			}, "", nil).status
		}
		assert.Equal(t, http.StatusTooManyRequests, last, "a twelfth sign-in within a minute from one network")
	})

	t.Run("guesses of one password", func(t *testing.T) {
		net := "2001:db9:" + uuid.NewString()[:4] + ":5"
		email := "guessed-" + uuid.NewString()[:8] + "@example.com"
		var last reply
		for i := range 6 {
			last = s.from(inNetwork(net, i), "POST", v1+"/auth/login", map[string]string{"email": email, "password": "wrong-password-1"}, "", nil)
		}
		refused := last.status == http.StatusTooManyRequests || strings.Contains(string(last.body), "too many attempts")
		assert.True(t, refused, "a sixth guess of one address's password from one network: %d %s", last.status, last.body)
	})

	t.Run("guesses of a spoken invite code", func(t *testing.T) {
		net := "2001:db9:" + uuid.NewString()[:4] + ":4"
		last := reply{}
		for i, code := range []string{"QQQ2", "QQQ3", "QQQ4", "QQQ5", "QQQ6", "QQQ7"} {
			last = s.from(inNetwork(net, i), "GET", v1+"/invites/"+code+"/preview", nil, "", nil)
		}
		assert.Equal(t, http.StatusTooManyRequests, last.status, "a sixth wrong code from one network: %s", last.body)
	})
}

// A visit's batch counts as the requests it stands for: a hundred changes in
// one request are a hundred of the person's budget, not one.
func TestAListBatchCountsAsItsOps(t *testing.T) {
	s := newAPIServer(t)
	const v1 = "/api/v1"
	owner, tok := s.user(t, "Batcher")
	g := idOf(t, s.do("POST", v1+"/groups", map[string]any{"name": "Batch home", "currency": "EUR"}, tok), "group")
	l := idOf(t, s.do("POST", v1+"/lists", map[string]any{"group_id": g, "name": "Batch list", "type": "shopping"}, tok), "list")
	middleware.ResetLimit("ratelimit:user:" + owner.String())

	batch := func(n int) reply {
		ops := make([]map[string]any, n)
		for i := range ops {
			ops[i] = map[string]any{"method": "POST", "path": "/lists/" + l + "/items", "idempotency_key": uuid.NewString(), "body": map[string]any{"name": "thing " + uuid.NewString()[:8]}}
		}
		return s.do("POST", v1+"/lists/ops", map[string]any{"ops": ops}, tok)
	}
	sent, refused := 0, 0
	for range 14 {
		switch r := batch(100); r.status {
		case http.StatusOK:
			sent++
		case http.StatusTooManyRequests:
			refused++
		default:
			t.Fatalf("batch: %d %s", r.status, trunc(r.body))
		}
	}
	// The budget is 1000 at once, a little more for the seconds this takes.
	assert.LessOrEqual(t, sent, 11, "batches of a hundred that went through at once")
	assert.Greater(t, refused, 0)
	var items int
	require.NoError(t, s.pool.QueryRow(context.Background(), `SELECT count(*) FROM list_items WHERE list_id = $1`, l).Scan(&items))
	assert.LessOrEqual(t, items, 1100, "lines one person put on a list within seconds")

	// A refused batch has spent nothing: what is left of the budget still
	// serves the person, and the batch goes through once it has filled up.
	middleware.ResetLimit("ratelimit:user:" + owner.String())
	for range 9 {
		require.Equal(t, http.StatusOK, batch(100).status)
	}
	require.Equal(t, http.StatusOK, batch(50).status)
	require.Equal(t, http.StatusTooManyRequests, batch(100).status, "fifty are left")
	require.Equal(t, http.StatusTooManyRequests, batch(100).status)
	for i := range 30 {
		require.Equal(t, http.StatusOK, batch(1).status, "single change %d after refused batches", i)
	}

	// A small visit is as cheap as ever.
	middleware.ResetLimit("ratelimit:user:" + owner.String())
	for range 20 {
		r := s.do("POST", v1+"/lists/ops", map[string]any{"ops": []map[string]any{
			{"method": "POST", "path": "/lists/" + l + "/items", "idempotency_key": uuid.NewString(), "body": map[string]any{"name": "one more"}},
		}}, tok)
		require.Equal(t, http.StatusOK, r.status, "%s", r.body)
	}
}

// A recipe has a size, so adding one to a list cannot write thousands of
// lines in one request; and a person may ask for so many page fetches.
func TestOneRequestCannotStandForThousands(t *testing.T) {
	s := newAPIServer(t)
	const v1 = "/api/v1"
	owner, tok := s.user(t, "Cook")
	g := idOf(t, s.do("POST", v1+"/groups", map[string]any{"name": "Cook home", "currency": "EUR"}, tok), "group")

	many := func(n int) []map[string]any {
		out := make([]map[string]any, n)
		for i := range out {
			out[i] = map[string]any{"name": fmt.Sprintf("thing %d", i), "quantity": "1"}
		}
		return out
	}
	steps := func(n int) []map[string]any {
		out := make([]map[string]any, n)
		for i := range out {
			out[i] = map[string]any{"description": fmt.Sprintf("step %d", i)}
		}
		return out
	}
	r := s.do("POST", v1+"/recipes", map[string]any{"group_id": g, "visibility": "household", "title": "Everything soup", "ingredients": many(5000)}, tok)
	assert.Equal(t, http.StatusBadRequest, r.status, "a recipe of 5000 ingredients: %s", trunc(r.body))
	r = s.do("POST", v1+"/recipes", map[string]any{"group_id": g, "visibility": "household", "title": "Endless soup", "steps": steps(5000)}, tok)
	assert.Equal(t, http.StatusBadRequest, r.status, "a recipe of 5000 steps: %s", trunc(r.body))

	fine := s.do("POST", v1+"/recipes", map[string]any{"group_id": g, "visibility": "household", "title": "Big soup", "ingredients": many(120), "steps": steps(40)}, tok)
	require.Equal(t, http.StatusCreated, fine.status, "a big recipe: %s", trunc(fine.body))
	id := idOf(t, fine, "recipe")
	r = s.do("PATCH", v1+"/recipes/"+id, map[string]any{"ingredients": many(5000)}, tok)
	assert.Equal(t, http.StatusBadRequest, r.status, "an edit to 5000 ingredients: %s", trunc(r.body))
	r = s.do("PATCH", v1+"/recipes/"+id, map[string]any{"ingredients": many(130)}, tok)
	assert.Equal(t, http.StatusOK, r.status, "an edit to 130 ingredients: %s", trunc(r.body))

	// Links to import: each has the server fetch a page. These are refused
	// before any fetch (their address is this machine's), which still counts.
	middleware.ResetLimit("ratelimit:user:" + owner.String())
	middleware.ResetLimit("ratelimit:clip:user:" + owner.String())
	statuses := map[int]int{}
	for i := range 40 {
		r := s.do("POST", v1+"/recipes/clip", map[string]any{"url": fmt.Sprintf("http://127.0.0.1:9/recipe-%d", i)}, tok)
		statuses[r.status]++
	}
	assert.Greater(t, statuses[http.StatusTooManyRequests], 0, "forty imports at once: %v", statuses)
	assert.LessOrEqual(t, 40-statuses[http.StatusTooManyRequests], 31, "imports let through at once: %v", statuses)
	// Pasted text is read here, with no fetch: never held back by that.
	r = s.do("POST", v1+"/recipes/clip", map[string]any{"text": "Soup\n\n2 carrots\n1 onion\n\nBoil it."}, tok)
	assert.NotEqual(t, http.StatusTooManyRequests, r.status)
}
