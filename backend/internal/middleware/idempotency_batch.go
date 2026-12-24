package middleware

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
	"sync"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/replay"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// requestHash is what an idempotency record remembers its request by.
func requestHash(method, uri string, body []byte) string {
	digest := sha256.Sum256(append([]byte(method+"\n"+uri+"\n"), body...))
	return hex.EncodeToString(digest[:])
}

// FirstTries is Idempotency for changes that are saved together, in one
// transaction (trip.DB.AsOne): their records are saved in it as well, so
// there is no claim. It is for keys nobody has sent before (New); a repeat
// goes through Idempotency, whose records these are.
type FirstTries struct {
	userID uuid.UUID
	mu     sync.Mutex
	keys   []string
	hashes map[string]string
	done   []record
}

// errKeyKnown says that one of the keys has been sent before.
var errKeyKnown = errors.New("an idempotency key of the batch is known already")

// NewFirstTries is for changes of the person asking.
func NewFirstTries(ctx context.Context) (*FirstTries, error) {
	userID, err := uuid.Parse(UserIDFromContext(ctx))
	if err != nil {
		return nil, api.ErrUnauthorized
	}
	return &FirstTries{userID: userID, hashes: map[string]string{}}, nil
}

// Add names a change by its key and answers the context it runs in. False
// for a key that cannot be used or was added before.
func (f *FirstTries) Add(ctx context.Context, key, method, uri string, body []byte) (context.Context, bool) {
	if key = strings.TrimSpace(key); key == "" {
		return ctx, true
	}
	if _, twice := f.hashes[key]; twice || len(key) > 128 || len(body) > maxIdempotencyBodyBytes {
		return ctx, false
	}
	f.keys, f.hashes[key] = append(f.keys, key), requestHash(method, uri, body)
	return replay.WithRequest(ctx, f.userID, key, f.hashes[key], func(context.Context) bool { return false }), true
}

// New fails when one of the keys is known: another try has run, or is
// running. One that starts in the same moment is met by Records.
func (f *FirstTries) New(ctx context.Context, db interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}) error {
	if len(f.keys) == 0 {
		return nil
	}
	var known bool
	err := db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM request_idempotency WHERE user_id = $1 AND idempotency_key = ANY($2))`,
		f.userID, f.keys).Scan(&known)
	if err == nil && known {
		return errKeyKnown
	}
	return err
}

// Answered keeps what the change named key was answered, for Records. A
// refusal is not kept, as ever.
func (f *FirstTries) Answered(key string, status int, contentType string, body []byte) {
	if key = strings.TrimSpace(key); key == "" {
		return
	}
	rec := record{recordKey: recordKey{f.userID, key}, status: status, contentType: contentType, body: body}
	if !rec.done() {
		return
	}
	f.mu.Lock()
	f.done = append(f.done, rec)
	f.mu.Unlock()
}

// Records is the statement that saves the answers. It fails when another try
// has taken one of the keys meanwhile, and nothing of the transaction is
// saved then.
func (f *FirstTries) Records() []trip.Statement {
	if len(f.done) == 0 {
		return nil
	}
	var keys, hashes, types []string
	var statuses []int32
	var bodies [][]byte
	for _, rec := range f.done {
		keys, hashes, types = append(keys, rec.key), append(hashes, f.hashes[rec.key]), append(types, rec.contentType)
		statuses, bodies = append(statuses, int32(rec.status)), append(bodies, rec.body)
	}
	return []trip.Statement{{SQL: `
		INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, state,
			response_status, response_content_type, response_body, completed_at)
		SELECT $1, a.key, a.hash, 'completed', a.status, a.content_type, a.body, NOW()
		FROM unnest($2::text[], $3::text[], $4::int[], $5::text[], $6::bytea[]) AS a(key, hash, status, content_type, body)
		ORDER BY a.key
	`, Args: []any{f.userID, keys, hashes, statuses, types, bodies}}}
}
