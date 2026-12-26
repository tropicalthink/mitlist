package main

import (
	"context"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/observability"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/selfhost"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// startWatching begins what runs for as long as the server does: the watch
// over outside services and the ways in (internal/watch), the mails and
// pushes that must arrive (services.Letters), and the nightly backup. It
// waits for nothing: a server whose mail provider is down starts all the
// same. stop ends it; safego.Wait waits for what is in hand.
func startWatching(cfg *config.Config, cnt *container.Container, pool *pgxpool.Pool, host *selfhost.Server, log *logger.Logger) (stop func()) {
	ctx, stop := context.WithCancel(context.Background())

	cnt.WatchServices()
	if host.BackupsOn() {
		watch.Here().InUse(watch.Backups, 30*time.Minute, host.LookAtBackups)
	}
	if host.WatchesDisk() {
		watch.Here().InUse(watch.Disk, 10*time.Minute, host.LookAtDisk)
	}
	letters := cnt.Letters()
	letters.SetNotices(cnt.NotificationService(), cnt.GroupService(), cnt.MemberClaimService())
	watch.Here().OnRecovery(letters.Recovered)

	watcher := watch.NewWatcher(pool, watch.Here(), watch.HereGates(), tellOutage(log, func(o watch.Outage) error {
		ctx, cancel := context.WithTimeout(ctx, time.Minute)
		defer cancel()
		return host.TellOwner(ctx, o, cnt.Mail().Send)
	}))
	safego.Go("watch the services", func() { watcher.Run(ctx) })
	safego.Go("deliver letters", func() { letters.Run(ctx) })
	safego.Go("listen for silence", func() { listenForSilence(ctx, pool, openGates(cfg), log) })
	safego.Go("daily backup", func() {
		host.RunDailyBackups(ctx, func(b *selfhost.Backup, err error) {
			if err != nil {
				// A warning, as the watch tells of it once and not every hour.
				log.Warn().Err(err).Msg("daily backup failed")
				return
			}
			log.Info().Str("file", b.Path).Int64("bytes", b.Size).Msg("daily backup made")
		})
	})
	return stop
}

// tellOutage logs an outage and its end, once each, and reports them to the
// error tracker and, on a self-host, to its owner. The log line skips the
// tracker's bridge: ReportOutage sends the better one.
func tellOutage(log *logger.Logger, owner func(watch.Outage) error) watch.Report {
	var mu sync.Mutex
	logged := map[string]bool{}
	return func(o watch.Outage) bool {
		key := o.ID.String()
		event := log.Error()
		if o.ClosedAt != nil {
			key, event = key+" over", log.Warn()
		}
		mu.Lock()
		if !logged[key] {
			logged[key] = true
			event.Bool(logger.SentrySkipField, true).Str("service", string(o.Service)).
				Str("kind", string(o.Kind)).Msg(observability.OutageLine(o))
			// Once, and not again if it fails: with mail down too, the server
			// page and the log have it.
			safego.Go("tell the owner", func() {
				if err := owner(o); err != nil {
					log.Warn().Err(err).Msg("could not mail the owner about it")
				}
			})
		}
		mu.Unlock()
		return observability.ReportOutage(o)
	}
}

// openGates are the ways in this server is set up to offer. Phones and
// browsers are both asked about where guests may start, whatever proof they
// have to bring: that a check keeps all of them out is what to notice.
func openGates(cfg *config.Config) []watch.Gate {
	var open []watch.Gate
	add := func(on bool, gates ...watch.Gate) {
		if on {
			open = append(open, gates...)
		}
	}
	add(true, watch.GateRefresh)
	add(cfg.GuestStartOn(), watch.GateGuestPhone, watch.GateGuestWeb)
	add(cfg.PasswordAuthEnabled, watch.GateSignInPass)
	add(cfg.PasswordAuthEnabled && cfg.EmailConfigured(), watch.GateEmailProven)
	add(cfg.GoogleClientID != "", watch.GateSignInGoogle)
	add(cfg.AppleClientID != "", watch.GateSignInApple)
	add(cfg.S3BucketName != "" || cfg.StorageLocalPath != "", watch.GateUpload)
	add(cfg.PushRelayURL != "" || cfg.FirebaseServiceAccount != "", watch.GatePush)
	return open
}

func listenForSilence(ctx context.Context, pool *pgxpool.Pool, open []watch.Gate, log *logger.Logger) {
	tick := time.NewTicker(time.Hour)
	defer tick.Stop()
	for {
		look, cancel := context.WithTimeout(ctx, time.Minute)
		err := watch.Silence(look, pool, open)
		cancel()
		if err != nil && ctx.Err() == nil {
			log.Warn().Err(err).Msg("could not look for ways in nobody uses any more")
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}
