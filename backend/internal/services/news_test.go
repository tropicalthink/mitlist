package services

import (
	"context"
	"fmt"
	"sync"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
)

// A hundred lines added in one go are told in a write or two, every name
// once and in the order they were added, and never mixed up with another
// person's or another list's.
func TestTellOfName_NamesThatWaitGoTogether(t *testing.T) {
	ctx := context.Background()
	ann, ben, groceries, hardware := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	var mu sync.Mutex
	heard, writes := map[string][]string{}, 0
	hear := func(who string) func(context.Context, []string) {
		return func(_ context.Context, names []string) {
			mu.Lock()
			defer mu.Unlock()
			heard[who] = append(heard[who], names...)
			writes++
		}
	}
	busy := make(chan struct{})
	for _, person := range []uuid.UUID{ann, ben} {
		tellAfter(ctx, person, func(context.Context) { <-busy })
	}
	var want []string
	for i := range 100 {
		name := fmt.Sprintf("thing %d", i)
		want = append(want, name)
		tellOfName(ctx, ann, groceries, name, hear("ann, groceries"))
	}
	tellOfName(ctx, ann, hardware, "nails", hear("ann, hardware"))
	tellOfName(ctx, ben, groceries, "milk", hear("ben, groceries"))
	close(busy)
	told(ctx, ann)
	told(ctx, ben)

	assert.Equal(t, map[string][]string{"ann, groceries": want, "ann, hardware": {"nails"}, "ben, groceries": {"milk"}}, heard)
	assert.Equal(t, 3, writes)

	// What comes after was not told yet.
	tellOfName(ctx, ann, groceries, "bread", hear("ann, groceries"))
	told(ctx, ann)
	assert.Equal(t, append(want, "bread"), heard["ann, groceries"])
}

// News of a change that was held and never saved is never told.
func TestHoldNews_WhatIsNotSavedIsNotTold(t *testing.T) {
	ann, list := uuid.New(), uuid.New()
	var heard []string
	tell := func(_ context.Context, names []string) { heard = append(heard, names...) }
	lost, _ := HoldNews(context.Background())
	tellOfName(lost, ann, list, "never saved", tell)
	saved, now := HoldNews(context.Background())
	tellOfName(saved, ann, list, "saved", tell)
	told(context.Background(), ann)
	assert.Empty(t, heard)
	now()
	told(context.Background(), ann)
	assert.Equal(t, []string{"saved"}, heard)
}
