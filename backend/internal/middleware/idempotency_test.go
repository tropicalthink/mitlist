package middleware

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/safego"
)

type memoryIdempotencyDB struct {
	mu      sync.Mutex
	records map[string]idempotencyRecord
	execs   int
	// losesClaims: the next claim is saved, its answer lost on the way.
	losesClaims bool
}

func (d *memoryIdempotencyDB) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.execs++
	if strings.Contains(sql, "SET state = 'completed'") {
		// A real pool refuses work on a cancelled context; mirror that so a
		// test can prove the finalisation survives a client disconnect.
		if err := ctx.Err(); err != nil {
			return pgconn.CommandTag{}, err
		}
		for i, userID := range args[0].([]uuid.UUID) {
			key := userID.String() + ":" + args[1].([]string)[i]
			record := d.records[key]
			record.state = "completed"
			record.status = int(args[2].([]int32)[i])
			record.contentType = args[3].([]string)[i]
			record.body = append([]byte(nil), args[4].([][]byte)[i]...)
			d.records[key] = record
		}
		return pgconn.NewCommandTag("UPDATE 1"), nil
	}
	key := args[0].(uuid.UUID).String() + ":" + args[1].(string)
	switch {
	case strings.Contains(sql, "SET created_at = 'epoch'"):
		record := d.records[key]
		if record.state != "processing" || record.contentType != args[2].(string) {
			return pgconn.NewCommandTag("UPDATE 0"), nil
		}
		record.state = "released"
		d.records[key] = record
		return pgconn.NewCommandTag("UPDATE 1"), nil
	default:
		return pgconn.CommandTag{}, errors.New("unexpected query")
	}
}

func (d *memoryIdempotencyDB) WriteRowOr(ctx context.Context, _, sql string, args ...any) pgx.Row {
	return d.QueryRow(ctx, sql, args...)
}

func (d *memoryIdempotencyDB) QueryRow(_ context.Context, sql string, args ...any) pgx.Row {
	d.mu.Lock()
	defer d.mu.Unlock()
	key := args[0].(uuid.UUID).String() + ":" + args[1].(string)
	record, ok := d.records[key]
	if strings.Contains(sql, "INSERT INTO request_idempotency") {
		d.execs++
		if ok && record.state != "released" {
			return claimRow{err: pgx.ErrNoRows}
		}
		d.records[key] = idempotencyRecord{requestHash: args[2].(string), state: "processing", contentType: args[4].(string)}
		if d.losesClaims {
			d.losesClaims = false
			return claimRow{err: errors.New("conn closed")}
		}
		return claimRow{again: ok}
	}
	return idempotencyRow{record: record, ok: ok}
}

type claimRow struct {
	again bool
	err   error
}

func (r claimRow) Scan(dest ...any) error {
	if r.err == nil {
		*(dest[0].(*bool)) = r.again
	}
	return r.err
}

type idempotencyRow struct {
	record idempotencyRecord
	ok     bool
}

func (r idempotencyRow) Scan(dest ...any) error {
	if !r.ok {
		return pgx.ErrNoRows
	}
	*(dest[0].(*string)) = r.record.requestHash
	*(dest[1].(*string)) = r.record.state
	*(dest[2].(*int)) = r.record.status
	*(dest[3].(*string)) = r.record.contentType
	*(dest[4].(*[]byte)) = append([]byte(nil), r.record.body...)
	*(dest[5].(*bool)) = r.record.state == "released"
	return nil
}

func TestIdempotency_ReplaysCompletedMutation(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord)}
	calls := 0
	handler := Idempotency(db)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		calls++
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_, _ = w.Write([]byte(`{"id":"one"}`))
	}))
	userID := uuid.New().String()

	request := func(body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/expenses", strings.NewReader(body))
		req = req.WithContext(WithUserID(req.Context(), userID))
		req.Header.Set("Idempotency-Key", "create-expense:one")
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, req)
		return response
	}

	first := request(`{"amount":100}`)
	second := request(`{"amount":100}`)
	require.Equal(t, http.StatusCreated, first.Code)
	require.Equal(t, first.Body.String(), second.Body.String())
	assert.Equal(t, "true", second.Header().Get("Idempotency-Replayed"))
	assert.Equal(t, 1, calls)

	mismatch := request(`{"amount":200}`)
	assert.Equal(t, http.StatusConflict, mismatch.Code)
	assert.Equal(t, 1, calls)
}

func TestIdempotency_FinalisesAfterClientDisconnect(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord)}
	handler := Idempotency(db)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	userID := uuid.New().String()

	// The client gives up (mobile timeout, tunnel drop) while the handler is
	// still running: its request context is cancelled before the middleware
	// gets to record the outcome.
	ctx, cancel := context.WithCancel(WithUserID(context.Background(), userID))
	cancel()
	req := httptest.NewRequest(http.MethodPost, "/api/v1/lists/x/items", strings.NewReader(`{"name":"Milk"}`)).WithContext(ctx)
	req.Header.Set("Idempotency-Key", "create-item:one")
	handler.ServeHTTP(httptest.NewRecorder(), req)

	// The outbox retries with the same key must get the stored answer, not
	// five minutes of 409 "still processing".
	retry := httptest.NewRequest(http.MethodPost, "/api/v1/lists/x/items", strings.NewReader(`{"name":"Milk"}`))
	retry = retry.WithContext(WithUserID(retry.Context(), userID))
	retry.Header.Set("Idempotency-Key", "create-item:one")
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, retry)

	assert.Equal(t, http.StatusOK, response.Code)
	assert.Equal(t, "true", response.Header().Get("Idempotency-Replayed"))
	assert.JSONEq(t, `{"ok":true}`, response.Body.String())
}

// A mutation writes its key twice, to claim it and to store the answer.
// Expired keys are left to the daily prune, not swept on every request (a
// 100-op list batch swept the table 100 times).
func TestIdempotency_ClaimsAndFinalisesInTwoWrites(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord)}
	handler := Idempotency(db)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))
	req := httptest.NewRequest(http.MethodPost, "/api/v1/lists/x/items", strings.NewReader(`{"name":"Milk"}`))
	req = req.WithContext(WithUserID(req.Context(), uuid.New().String()))
	req.Header.Set("Idempotency-Key", "create-item:two-writes")
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, req)

	require.Equal(t, http.StatusOK, response.Code)
	require.True(t, safego.Wait(context.Background()))
	assert.Equal(t, 2, db.execs)
}

func sendWithKey(handler http.Handler, userID, key string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1/expenses", strings.NewReader(`{"amount":100}`))
	req = req.WithContext(WithUserID(req.Context(), userID))
	req.Header.Set("Idempotency-Key", key)
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, req)
	return response
}

// A try that failed or panicked may have saved its work before that. The
// next one runs at once, makes the same ids, and knows to look for them.
func TestIdempotency_ATryThatFailedIsRepeatedWithTheSameIDs(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord)}
	var ids []uuid.UUID
	var agains []bool
	handler := Idempotency(db)(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id, again := replay.ID(r.Context(), "expense"), replay.Again(r.Context())
		ids, agains = append(ids, id), append(agains, again)
		switch len(ids) {
		case 1:
			w.WriteHeader(http.StatusServiceUnavailable)
		case 2:
			panic("boom")
		default:
			w.WriteHeader(http.StatusCreated)
		}
	}))
	userID := uuid.NewString()

	assert.Equal(t, http.StatusServiceUnavailable, sendWithKey(handler, userID, "k").Code)
	assert.Panics(t, func() { sendWithKey(handler, userID, "k") })
	assert.Equal(t, http.StatusCreated, sendWithKey(handler, userID, "k").Code)
	assert.Equal(t, []bool{false, true, true}, agains)
	assert.Equal(t, ids[0], ids[1])
	assert.Equal(t, ids[0], ids[2])

	other := sendWithKey(handler, userID, "another key")
	require.Equal(t, http.StatusCreated, other.Code)
	assert.NotEqual(t, ids[0], ids[3])
}

// The connection broke between the claim being saved and its answer: the
// request fails, and the key is free for the next try at once instead of
// waiting until the claim goes stale.
func TestIdempotency_AClaimWhoseAnswerWasLostIsGivenBack(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord), losesClaims: true}
	made := 0
	handler := Idempotency(db)(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		made++
		w.WriteHeader(http.StatusCreated)
	}))
	userID := uuid.NewString()
	assert.GreaterOrEqual(t, sendWithKey(handler, userID, "k").Code, 500)
	assert.Equal(t, http.StatusCreated, sendWithKey(handler, userID, "k").Code)
	assert.Equal(t, 1, made)
}

// A request that is late to give its key back leaves alone the claim another
// try has made since.
func TestIdempotency_OnlyItsOwnClaimIsGivenBack(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord)}
	userID := uuid.New()
	claimed, _, err := claimIdempotency(context.Background(), db, userID, "k", "hash", "mine")
	require.NoError(t, err)
	require.True(t, claimed)
	releaseIdempotency(context.Background(), db, userID, "k", "another's")
	assert.Equal(t, "processing", db.records[userID.String()+":k"].state)
	releaseIdempotency(context.Background(), db, userID, "k", "mine")
	assert.Equal(t, "released", db.records[userID.String()+":k"].state)
}

// "Try again" sends the same key, so a refusal is not the answer forever.
func TestIdempotency_ARefusalIsNotRemembered(t *testing.T) {
	db := &memoryIdempotencyDB{records: make(map[string]idempotencyRecord)}
	status := http.StatusTooManyRequests
	handler := Idempotency(db)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(status) }))
	userID := uuid.NewString()
	require.Equal(t, http.StatusTooManyRequests, sendWithKey(handler, userID, "k").Code)
	status = http.StatusCreated
	require.Equal(t, http.StatusCreated, sendWithKey(handler, userID, "k").Code)
}
