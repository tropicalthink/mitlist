package safego

import (
	"context"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestLanes_KeepTheOrderOfOneKeyAndDoNotHoldUpAnother(t *testing.T) {
	var l Lanes
	var mu sync.Mutex
	var got []int
	hold := make(chan struct{})
	l.Go("test", "a", func() { <-hold })
	for i := range 50 {
		l.Go("test", "a", func() {
			mu.Lock()
			defer mu.Unlock()
			got = append(got, i)
		})
	}
	other := make(chan struct{})
	l.Go("test", "b", func() { close(other) })
	select {
	case <-other:
	case <-time.After(5 * time.Second):
		t.Fatal("b waits for a")
	}
	close(hold)
	l.Done(context.Background(), "a")
	mu.Lock()
	defer mu.Unlock()
	require.Len(t, got, 50)
	require.IsIncreasing(t, got)
}

func TestLanes_OnePanicDoesNotEndTheLane(t *testing.T) {
	var l Lanes
	done := false
	l.Go("test", "a", func() { panic("no") })
	l.Go("test", "a", func() { done = true })
	require.True(t, Wait(context.Background()))
	require.True(t, done)
	require.Empty(t, l.lanes)
	require.Zero(t, l.waiting)
}
