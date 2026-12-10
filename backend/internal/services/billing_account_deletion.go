package services

import (
	"context"
	"fmt"

	"github.com/rs/zerolog/log"
)

// StopBillingOfDeletedAccounts tells Polar to end, at the close of the paid
// period, every subscription still renewing for an account that was deleted
// or a guest that was retired. Deleting an account never waits on Polar: this
// runs after the deletion and again on a schedule, and a subscription stays
// in the sweep until Polar has taken the cancel, so a refusal is retried and
// never lost. App Store and Play subscriptions cannot be cancelled by a
// server; the app tells the person to cancel those before deleting.
func (s *BillingService) StopBillingOfDeletedAccounts(ctx context.Context) error {
	if s == nil || !s.client.Enabled() {
		return nil
	}
	ids, err := s.repo.ListRenewingPolarSubscriptionsOfDeletedOwners(ctx)
	if err != nil {
		return err
	}
	failed := 0
	for _, id := range ids {
		if err := s.client.CancelAtPeriodEnd(ctx, id); err != nil {
			failed++
			log.Error().Err(err).Str("subscription_id", id).Msg("cancel polar subscription of a deleted account; retried on the next sweep")
			continue
		}
		if err := s.repo.MarkCancelAtPeriodEnd(ctx, "polar", id); err != nil {
			failed++
			log.Error().Err(err).Str("subscription_id", id).Msg("record polar cancel of a deleted account")
		}
	}
	if failed > 0 {
		return fmt.Errorf("%d of %d polar subscriptions of deleted accounts still renew", failed, len(ids))
	}
	return nil
}
