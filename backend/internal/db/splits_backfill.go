package db

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/pkg/logger"
)

// BackfillSplitsGroupID fills splits.group_id from each split's expense for
// splits written before the column existed or by an older API during a
// rolling deploy, 5,000 rows a statement so no lock is held for long. It
// stops when a batch fills nothing. Run again, it finds nothing to do.
func BackfillSplitsGroupID(ctx context.Context, pool *pgxpool.Pool, log *logger.Logger) {
	start := time.Now()
	var total int64
	for {
		tag, err := pool.Exec(ctx, `
			UPDATE splits s SET group_id = e.group_id
			  FROM expenses e
			 WHERE e.id = s.expense_id
			   AND s.ctid IN (SELECT ctid FROM splits WHERE group_id IS NULL LIMIT 5000)`)
		if err != nil {
			log.Warn().Err(err).Int64("filled", total).Msg("splits group_id backfill stopped")
			return
		}
		if tag.RowsAffected() == 0 {
			break
		}
		total += tag.RowsAffected()
	}
	if total > 0 {
		log.Info().Int64("filled", total).Dur("took", time.Since(start)).Msg("splits group_id backfilled")
	}
}
