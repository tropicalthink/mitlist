package safego

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestAPanicEndsOnlyItsOwnWork(t *testing.T) {
	var broken map[string]int
	Go("broken", func() { broken["x"]++ })
	done := false
	Go("fine", func() { time.Sleep(30 * time.Millisecond); done = true })
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	require.True(t, Wait(ctx))
	require.True(t, done, "shutdown waits for what still runs")

	require.ErrorContains(t, Run("job", func() { broken["x"]++ }), "nil map")
	require.NoError(t, Run("job", func() {}))
}

func TestWaitGivesUpWithItsContext(t *testing.T) {
	release := make(chan struct{})
	Go("stuck", func() { <-release })
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	require.False(t, Wait(ctx))
	close(release)
}
