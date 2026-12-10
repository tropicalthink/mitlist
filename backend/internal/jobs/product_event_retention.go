package jobs

import (
	"context"
	"time"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// productEventRetentionMonths is how long a product event is kept (D-26).
const productEventRetentionMonths = 13

// productEventPruneBatch caps the rows one DELETE statement removes.
const productEventPruneBatch = 5000

type productEventPruner interface {
	DeleteOlderThan(ctx context.Context, cutoff time.Time, batch int) (int64, error)
}

// ProductEventRetention deletes product events that occurred more than
// productEventRetentionMonths ago.
type ProductEventRetention struct {
	repo productEventPruner
	log  *logger.Logger
	now  func() time.Time
}

func NewProductEventRetention(db repositories.DBTX, log *logger.Logger) *ProductEventRetention {
	return &ProductEventRetention{repo: repositories.NewProductEventRepository(db), log: log, now: time.Now}
}

func (j *ProductEventRetention) Run() {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	_, _ = j.run(ctx)
}

func (j *ProductEventRetention) run(ctx context.Context) (int64, error) {
	cutoff := j.now().UTC().AddDate(0, -productEventRetentionMonths, 0)
	deleted, err := j.repo.DeleteOlderThan(ctx, cutoff, productEventPruneBatch)
	if err != nil {
		j.log.WithError(err).Error().Int64("deleted", deleted).Msg("product event retention: delete failed")
		return deleted, err
	}
	j.log.Info().Time("cutoff", cutoff).Int64("deleted", deleted).Msg("product event retention")
	return deleted, nil
}
