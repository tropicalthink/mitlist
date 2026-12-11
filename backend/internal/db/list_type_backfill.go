package db

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/pkg/logger"
)

// BackfillUntypedLists gives each list whose type a rename before 987969bd
// erased its kind back, from what it holds: a list with an item linked to a
// grocery or carrying a price is a shopping list, any other a to-do list.
// 5,000 lists a statement so no lock is held for long; it stops when a batch
// types nothing. Run again, it finds nothing to do.
func BackfillUntypedLists(ctx context.Context, pool *pgxpool.Pool, log *logger.Logger) {
	start := time.Now()
	var total int64
	for {
		tag, err := pool.Exec(ctx, `
			UPDATE lists l
			   SET type = CASE WHEN EXISTS (
			         SELECT 1 FROM list_items i
			          WHERE i.list_id = l.id
			            AND (i.canonical_item_id IS NOT NULL OR i.price_cents > 0)
			       ) THEN 'shopping' ELSE 'todo' END
			 WHERE l.id IN (SELECT id FROM lists WHERE type = '' LIMIT 5000)`)
		if err != nil {
			log.Warn().Err(err).Int64("typed", total).Msg("untyped lists backfill stopped")
			return
		}
		if tag.RowsAffected() == 0 {
			break
		}
		total += tag.RowsAffected()
	}
	if total > 0 {
		log.Info().Int64("typed", total).Dur("took", time.Since(start)).Msg("untyped lists typed from their items")
	}
}
