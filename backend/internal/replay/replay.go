// Package replay gives what a request makes an id that is the same each time
// the request is sent.
//
// A phone sends a change again until it hears an answer, and an answer can
// be lost after the change was saved: the database connection drops on the
// commit, or the node dies. The Idempotency-Key record is then not there to
// answer from, and the request runs again. With the id settled by the key,
// the second run finds what the first one saved instead of saving the
// expense twice.
package replay

import (
	"context"
	"strconv"
	"sync"

	"github.com/google/uuid"
)

type request struct {
	name  string
	again func(context.Context) bool
	mu    sync.Mutex
	made  map[string]int
}

type contextKey struct{}

// namespace separates these ids from any other name-based ones.
var namespace = uuid.MustParse("5f0c3f4e-1c56-4d0b-9f0e-6d2b7a1f8c11")

// WithRequest names the request ctx belongs to: who sent it, its key and
// what it asks. again answers, once that is known, whether an earlier try may
// have run.
func WithRequest(ctx context.Context, userID uuid.UUID, key, hash string, again func(context.Context) bool) context.Context {
	return context.WithValue(ctx, contextKey{}, &request{
		name: userID.String() + "\n" + key + "\n" + hash, again: again, made: map[string]int{},
	})
}

// Again reports whether an earlier try of the request may have made what this
// one is about to.
func Again(ctx context.Context) bool {
	r, ok := ctx.Value(contextKey{}).(*request)
	return ok && r.again(ctx)
}

// ID is the id for the next thing of this kind the request makes. Without a
// named request it is uuid.Nil: whoever saves it picks a random one.
func ID(ctx context.Context, kind string) uuid.UUID {
	r, ok := ctx.Value(contextKey{}).(*request)
	if !ok {
		return uuid.Nil
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.made[kind]++
	return r.id(kind, r.made[kind])
}

// Next is what ID will answer next, for something that may yet turn out not
// to be made this way.
func Next(ctx context.Context, kind string) uuid.UUID {
	r, ok := ctx.Value(contextKey{}).(*request)
	if !ok {
		return uuid.Nil
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.id(kind, r.made[kind]+1)
}

func (r *request) id(kind string, n int) uuid.UUID {
	return uuid.NewSHA1(namespace, []byte(r.name+"\n"+kind+"\n"+strconv.Itoa(n)))
}
