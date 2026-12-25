package watch

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/testdb"
)

// Two servers add to one row; what a database that is away did not take is
// counted later, once.
func TestDailyCountsAreShared(t *testing.T) {
	db := testdb.New(t)
	ctx := context.Background()
	a, b := &Counts{}, &Counts{}
	sent := dailyKey{"email_tip", "sent"}
	a.add(sent, 2)
	a.add(dailyKey{"email_tip", "failed"}, 1)
	b.add(sent, 3)
	gone, cancel := context.WithCancel(ctx)
	cancel()
	require.Error(t, a.flush(gone, db))
	a.add(sent, 1)
	for range 2 {
		require.NoError(t, a.flush(ctx, db))
		require.NoError(t, b.flush(ctx, db))
	}
	var n, rows int64
	require.NoError(t, db.QueryRow(ctx, "SELECT count FROM daily_counts WHERE what = 'email_tip' AND outcome = 'sent' AND day = (now() AT TIME ZONE 'UTC')::date").Scan(&n))
	require.NoError(t, db.QueryRow(ctx, "SELECT count(*) FROM daily_counts").Scan(&rows))
	require.EqualValues(t, 6, n)
	require.EqualValues(t, 2, rows)
}
