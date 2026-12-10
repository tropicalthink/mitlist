package jobs

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/pkg/logger"
)

type fakeProductEventPruner struct {
	cutoff  time.Time
	batch   int
	deleted int64
	err     error
}

func (f *fakeProductEventPruner) DeleteOlderThan(_ context.Context, cutoff time.Time, batch int) (int64, error) {
	f.cutoff, f.batch = cutoff, batch
	return f.deleted, f.err
}

func TestProductEventRetention_DeletesEventsOlderThanThirteenMonths(t *testing.T) {
	now := time.Date(2026, 12, 10, 4, 10, 0, 0, time.UTC)
	repo := &fakeProductEventPruner{deleted: 42}
	job := &ProductEventRetention{repo: repo, log: logger.New("test"), now: func() time.Time { return now }}

	deleted, err := job.run(context.Background())

	require.NoError(t, err)
	assert.EqualValues(t, 42, deleted)
	assert.Equal(t, time.Date(2025, 11, 10, 4, 10, 0, 0, time.UTC), repo.cutoff)
	assert.Positive(t, repo.batch)
}

func TestProductEventRetention_DeleteFailureIsReported(t *testing.T) {
	repo := &fakeProductEventPruner{err: errors.New("down")}
	job := &ProductEventRetention{repo: repo, log: logger.New("test"), now: time.Now}
	_, err := job.run(context.Background())
	assert.Error(t, err)
}
