package jobs

import (
	"context"
	"errors"
	"runtime/debug"
	"sync"
	"time"

	"github.com/getsentry/sentry-go"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/robfig/cron/v3"
	"github.com/rs/zerolog"
)

// Runner manages all background jobs using robfig/cron/v3.
type Runner struct {
	cron       *cron.Cron
	db         repositories.DBTX
	push       Pusher
	dispatcher NotificationDispatcher
	log        *logger.Logger
	jobs       []jobMeta
	entryNames map[cron.EntryID]string
	sentryOn   bool
	// hub carries the events jobs publish to open apps; nil publishes none.
	hub *sse.Hub
	// abandonedMode: what the abandoned household cleanup does.
	abandonedMode AbandonedHouseholdMode

	// errors counts the errors each job has logged (Log), runs when each one
	// last ended.
	mu     sync.Mutex
	errors map[string]int
	runs   map[string]*jobRuns
	stop   context.CancelFunc
	minded context.Context
}

type jobRuns struct {
	schedule cron.Schedule
	lastEnd  time.Time
}

// Log is a job's own logger: an error it writes makes that run a failed one,
// which is how a job that no longer does its work is noticed (internal/watch).
// Something that concerns one row and is no fault of ours is a warning.
func (r *Runner) Log(job string) *logger.Logger {
	return &logger.Logger{Logger: r.log.Hook(zerolog.HookFunc(func(_ *zerolog.Event, level zerolog.Level, _ string) {
		if level >= zerolog.ErrorLevel && level <= zerolog.PanicLevel {
			r.mu.Lock()
			r.errors[job]++
			r.mu.Unlock()
		}
	}))}
}

func (r *Runner) errorsOf(job string) int {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.errors[job]
}

// SetHub gives jobs that change a household the SSE hub to tell it with.
// Call before RegisterAll.
func (r *Runner) SetHub(h *sse.Hub) { r.hub = h }

// SetAbandonedHouseholdMode sets what the abandoned household cleanup does
// (ABANDONED_HOUSEHOLD_CLEANUP). Call before RegisterAll; unset, it is a dry
// run.
func (r *Runner) SetAbandonedHouseholdMode(m AbandonedHouseholdMode) { r.abandonedMode = m }

// EnableSentryMonitoring turns on GlitchTip cron check-ins and panic capture for
// scheduled jobs. Call before Start. It is a no-op unless Sentry is initialized.
func (r *Runner) EnableSentryMonitoring(on bool) { r.sentryOn = on }

type jobMeta struct {
	Name     string    `json:"name"`
	Schedule string    `json:"schedule"`
	Enabled  bool      `json:"enabled"`
	NextRun  time.Time `json:"next_run,omitempty"`
}

// skipLogger says that a job was skipped because its last run still goes.
type skipLogger struct{ log *logger.Logger }

func (l skipLogger) Info(string, ...interface{}) {
	l.log.Warn().Msg("job skipped: its last run is still going")
}

func (l skipLogger) Error(err error, msg string, _ ...interface{}) {
	l.log.Error().Err(err).Msg(msg)
}

// NewRunner creates a new job runner.
func NewRunner(db repositories.DBTX, pushSvc Pusher, log *logger.Logger) *Runner {
	r := &Runner{
		cron:       newCron(log),
		db:         db,
		push:       pushSvc,
		log:        log,
		entryNames: make(map[cron.EntryID]string),
		errors:     map[string]int{},
		runs:       map[string]*jobRuns{},
	}
	r.minded, r.stop = context.WithCancel(context.Background())
	return r
}

// NewRunnerWithDispatcher creates a Runner that routes notifications through the dispatcher.
func NewRunnerWithDispatcher(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *Runner {
	r := &Runner{
		cron:       newCron(log),
		db:         db,
		dispatcher: dispatcher,
		log:        log,
		entryNames: make(map[cron.EntryID]string),
		errors:     map[string]int{},
		runs:       map[string]*jobRuns{},
	}
	r.minded, r.stop = context.WithCancel(context.Background())
	return r
}

// jobLimit is the longest a run of a job may take. A run that waits for
// something that never answers would otherwise be its last: the schedule
// passes every tick while it is still going.
const jobLimit = 10 * time.Minute

func jobContext() (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.Background(), jobLimit)
}

// newCron runs each job on its own schedule, one at a time: a run still going
// at the next tick makes that tick pass. The skip is written down through the
// logger, so it has to have one: with nil it took the whole server down the
// first time a slow database made a job outlast its interval. Recover is
// outermost, so nothing around a job can do that either.
func newCron(log *logger.Logger) *cron.Cron {
	return cron.New(cron.WithChain(
		cron.Recover(cron.DefaultLogger),
		cron.SkipIfStillRunning(skipLogger{log}),
	))
}

// RegisterAll registers all background jobs with their schedules.
func (r *Runner) RegisterAll() {
	// T82: Chore scheduler — daily at 00:01
	cs := NewChoreScheduler(r.db, r.Log("chore-scheduler"))
	r.register("chore-scheduler", "1 0 * * *", cs.Run, true)

	// The cleaning plan's weeks and the bins that were collected: every
	// quarter of an hour, so that no zone waits long after its midnight.
	r.register("chore-days", "*/15 * * * *", NewChoreDays(r.db, r.hub, r.Log("chore-days")).Run, true)

	// T84: Recurring expense — hourly
	var re *RecurringExpenseJob
	if r.dispatcher != nil {
		re = NewRecurringExpenseJobWithDispatcher(r.db, r.dispatcher, r.Log("recurring-expense"))
	} else {
		re = NewRecurringExpenseJob(r.db, r.push, r.Log("recurring-expense"))
	}
	re.SetHub(r.hub)
	r.register("recurring-expense", "0 * * * *", re.Run, true)

	// Chore reminder: hourly; each household hears at its own morning
	var cr *ChoreReminder
	if r.dispatcher != nil {
		cr = NewChoreReminderWithDispatcher(r.db, r.dispatcher, r.Log("chore-reminder"))
	} else {
		cr = NewChoreReminder(r.db, r.push, r.Log("chore-reminder"))
	}
	r.register("chore-reminder", "0 * * * *", cr.Run, true)

	// Weekly summary: hourly; each household's arrives Monday at its own morning
	var ws *WeeklySummary
	if r.dispatcher != nil {
		ws = NewWeeklySummaryWithDispatcher(r.db, r.dispatcher, r.Log("weekly-summary"))
	} else {
		ws = NewWeeklySummary(r.db, r.push, r.Log("weekly-summary"))
	}
	r.register("weekly-summary", "0 * * * *", ws.Run, true)

	// Pinwall reminders — every minute
	var pr *PinwallReminder
	if r.dispatcher != nil {
		pr = NewPinwallReminderWithDispatcher(r.db, r.dispatcher, r.Log("pinwall-reminder"))
	} else {
		pr = NewPinwallReminder(r.db, r.push, r.Log("pinwall-reminder"))
	}
	r.register("pinwall-reminder", "* * * * *", pr.Run, true)

	// List reminders — every minute
	var lr *ListReminder
	if r.dispatcher != nil {
		lr = NewListReminderWithDispatcher(r.db, r.dispatcher, r.Log("list-reminder"))
	} else {
		lr = NewListReminder(r.db, r.push, r.Log("list-reminder"))
	}
	r.register("list-reminder", "* * * * *", lr.Run, true)

	// List item digests — every minute. This requires the durable notification
	// dispatcher, so legacy push-only runners do not consume the queue.
	if r.dispatcher != nil {
		ld := NewListNotificationDigest(r.db, r.dispatcher, r.Log("list-notification-digest"))
		r.register("list-notification-digest", "* * * * *", ld.Run, true)
	}

	// Activity digests (meal plan edits, expenses added in a row) — every
	// minute. Needs a dispatcher that can bypass its own coalescing, otherwise
	// the summary would be queued again instead of delivered.
	if immediate, ok := r.dispatcher.(ImmediateNotificationDispatcher); ok {
		ad := NewActivityNotificationDigest(r.db, immediate, r.Log("activity-notification-digest"))
		r.register("activity-notification-digest", "* * * * *", ad.Run, true)
	}

	// Temporary members (D-62): settle-up reminders a few days before a
	// member's last day, then the stay ends once that day is over. Hourly, so
	// each household is served in its own morning and right after its
	// midnight.
	ms := NewMemberStays(r.db, r.dispatcher, r.Log("member-stays"))
	ms.SetHub(r.hub)
	r.register("member-stays", "5 * * * *", ms.Run, true)

	// "That was me" (plans/071, D-83): claims whose guest came back end,
	// unanswered ones lapse, and a household of only the two completes after
	// a day. Every ten minutes.
	r.register("member-claims", "*/10 * * * *", NewMemberClaims(r.db, r.hub, r.Log("member-claims")).Run, true)

	// Guest lifecycle — daily at 03:15. Guests are locked after 30 days without
	// activity and retained for a 180-day recovery grace period before cleanup.
	gc := NewGuestCleanup(r.db, r.Log("guest-cleanup"))
	gc.SetHub(r.hub)
	r.register("guest-cleanup", "15 3 * * *", gc.Run, true)

	// Abandoned households (only retired guests ever lived there) — daily at
	// 03:30, after the guest cleanup retires guests.
	abandoned := ParseAbandonedHouseholdMode(string(r.abandonedMode))
	r.register("abandoned-households", "30 3 * * *", NewAbandonedHouseholds(r.db, abandoned, r.Log("abandoned-households")).Run, abandoned != AbandonedHouseholdsOff)

	// Expired auth and replay rows — daily at 03:40.
	r.register("dead-row-prune", "40 3 * * *", NewDeadRowPrune(r.db, r.Log("dead-row-prune")).Run, true)

	// Weekly household activation number (plans/048 stage 8) — Monday 08:00.
	ar := NewActivationReport(r.db, r.Log("activation-report"))
	r.register("activation-report", "0 8 * * 1", ar.Run, true)

	// Product events retention (D-26) — daily at 04:10, after the other
	// night-time sweeps.
	pe := NewProductEventRetention(r.db, r.Log("product-events-prune"))
	r.register("product-events-prune", "10 4 * * *", pe.Run, true)
}

// RegisterOnboardingTips adds the post-sign-up email series, hourly at :20.
// Separate from RegisterAll because it needs the mail service and the public
// URLs, which the runner does not otherwise know about.
func (r *Runner) RegisterOnboardingTips(job *OnboardingTips) {
	if job == nil {
		return
	}
	r.register("onboarding-tips", "20 * * * *", job.Run, true)
}

// RegisterReengagement adds the feedback check-in for lapsed accounts, daily
// at 16:40 UTC: early evening across Europe, when people read personal mail.
func (r *Runner) RegisterReengagement(job *Reengagement) {
	if job == nil {
		return
	}
	r.register("reengagement", "40 16 * * *", job.Run, true)
}

// RegisterExternalCalendarRefresh adds the ICS poller for shared household
// calendars, every 30 minutes. Separate from RegisterAll because it needs
// the external calendar service (its URL key and the SSE hub).
func (r *Runner) RegisterExternalCalendarRefresh(job *ExternalCalendarRefresh) {
	if job == nil {
		return
	}
	r.register("external-calendar-refresh", "*/30 * * * *", job.Run, true)
}

// RegisterDailyNumbers sends finished days' counts to the studio's back
// office (internal/people), every hour so that a missed one follows soon.
func (r *Runner) RegisterDailyNumbers(fn func()) {
	r.register("daily-numbers", "17 * * * *", fn, true)
}

// RegisterAttachmentCleanup adds the storage reservation sweeper. It is kept
// separate from RegisterAll because it depends on the configured object store.
func (r *Runner) RegisterAttachmentCleanup(fn func()) {
	if fn == nil {
		return
	}
	r.register("attachment-cleanup", "*/15 * * * *", fn, true)
}

// RegisterBillingStop adds the sweep that cancels the web subscriptions of
// deleted accounts, every 15 minutes. Separate from RegisterAll because it
// needs the billing service.
func (r *Runner) RegisterBillingStop(fn func()) {
	if fn == nil {
		return
	}
	r.register("billing-stop-deleted", "*/15 * * * *", fn, true)
}

// RegisterBillingWebhookPrune adds the daily sweep of remembered webhook
// delivery ids, at 03:50 UTC.
func (r *Runner) RegisterBillingWebhookPrune(fn func()) {
	if fn == nil {
		return
	}
	r.register("billing-webhook-prune", "50 3 * * *", fn, true)
}

func (r *Runner) register(name, spec string, fn func(), enabled bool) {
	meta := jobMeta{
		Name:     name,
		Schedule: spec,
		Enabled:  enabled,
	}

	if !enabled {
		r.log.Info().Str("job", name).Msg("job registered but disabled")
		r.jobs = append(r.jobs, meta)
		return
	}

	id, err := r.cron.AddFunc(spec, r.wrapJob(name, spec, fn))
	if err != nil {
		r.log.Error().Err(err).Str("job", name).Str("schedule", spec).Msg("failed to register job")
		watch.Note(watch.Job(name), watch.As(watch.Missing, err))
		watch.Note(watch.Job(name), watch.As(watch.Missing, err))
		r.jobs = append(r.jobs, meta)
		return
	}

	r.entryNames[id] = name
	entry := r.cron.Entry(id)
	r.mu.Lock()
	r.runs[name] = &jobRuns{schedule: entry.Schedule, lastEnd: time.Now()}
	r.mu.Unlock()
	meta.NextRun = entry.Next
	r.jobs = append(r.jobs, meta)
	r.log.Info().Str("job", name).Str("schedule", spec).Time("next_run", entry.Next).Msg("job registered")
}

// wrapJob adds structured start/finish logging, panic capture, and (when Sentry
// monitoring is enabled) GlitchTip cron check-ins around a job's run function.
// A panic is captured and logged but not re-thrown, so one job failing never
// takes down the scheduler.
func (r *Runner) wrapJob(name, spec string, fn func()) func() {
	monitorConfig := &sentry.MonitorConfig{Schedule: sentry.CrontabSchedule(spec)}
	checksIn := slowerThanEveryMinute(spec)

	return func() {
		hub := sentry.CurrentHub().Clone()
		hub.Scope().SetTag("job", name)
		ctx := sentry.SetHubOnContext(context.Background(), hub)

		var checkInID *sentry.EventID
		if r.sentryOn && checksIn {
			checkInID = hub.CaptureCheckIn(&sentry.CheckIn{
				MonitorSlug: name,
				Status:      sentry.CheckInStatusInProgress,
			}, monitorConfig)
		}

		start := time.Now()
		r.log.Debug().Str("job", name).Time("start", start).Msg("job started")

		status, errorsBefore := sentry.CheckInStatusOK, r.errorsOf(name)
		func() {
			defer func() {
				if rec := recover(); rec != nil {
					status = sentry.CheckInStatusError
					hub.RecoverWithContext(ctx, rec)
					r.log.Error().
						// Already captured via hub.RecoverWithContext above.
						Bool(logger.SentrySkipField, true).
						Str("job", name).
						Interface("panic", rec).
						Str("stack", string(debug.Stack())).
						Msg("job panic recovered")
				}
			}()
			fn()
		}()

		if status == sentry.CheckInStatusOK && r.errorsOf(name) > errorsBefore {
			status = sentry.CheckInStatusError
		}
		r.ended(name, status == sentry.CheckInStatusOK)

		duration := time.Since(start)
		if r.sentryOn && checkInID != nil {
			hub.CaptureCheckIn(&sentry.CheckIn{
				ID:          *checkInID,
				MonitorSlug: name,
				Status:      status,
				Duration:    duration,
			}, monitorConfig)
		}
		r.log.Debug().Str("job", name).Dur("duration", duration).Msg("job finished")
	}
}

// ended notes that a job ran, and whether it did its work.
func (r *Runner) ended(name string, ok bool) {
	r.mu.Lock()
	if run := r.runs[name]; run != nil {
		run.lastEnd = time.Now()
	}
	r.mu.Unlock()
	if ok {
		watch.Note(watch.Job(name), nil)
	} else {
		watch.Note(watch.Job(name), watch.As(watch.Failed, errors.New("the job logged an error or panicked")))
	}
}

// missing names the jobs that have not run for two of their turns and a run's
// length more. It goes by the time that passed, not by the clock on the wall,
// which can be set back and make the schedule wait for a day long gone.
func (r *Runner) missing(now time.Time) (names []string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	for name, run := range r.runs {
		next := run.schedule.Next(now)
		if now.Sub(run.lastEnd) > 2*run.schedule.Next(next).Sub(next)+jobLimit+5*time.Minute {
			names = append(names, name)
		}
	}
	return names
}

// mind tells of jobs that no longer run.
func (r *Runner) mind() {
	tick := time.NewTicker(5 * time.Minute)
	defer tick.Stop()
	for {
		select {
		case <-r.minded.Done():
			return
		case <-tick.C:
			for _, name := range r.missing(time.Now()) {
				watch.Note(watch.Job(name), watch.As(watch.Missing, errors.New("the job has not run when it should have")))
			}
		}
	}
}

// slowerThanEveryMinute says whether a job on spec checks in with the cron
// monitor. Every-minute jobs do not: at two posts a run they sent ~11.5k a
// day, and a stopped scheduler still shows as the hourly and daily jobs'
// missed check-ins. Their panics are reported all the same.
func slowerThanEveryMinute(spec string) bool {
	schedule, err := cron.ParseStandard(spec)
	if err != nil {
		return true
	}
	next := schedule.Next(time.Now())
	return schedule.Next(next).Sub(next) > time.Minute
}

// Start begins the cron scheduler.
func (r *Runner) Start() {
	r.cron.Start()
	safego.Go("mind the jobs", r.mind)
	r.log.Info().Msg("job runner started")
}

// Stop gracefully shuts down the runner, waiting for running jobs to finish.
func (r *Runner) Stop(shutdownCtx context.Context) {
	r.log.Info().Msg("stopping job runner")
	r.stop()
	doneCtx := r.cron.Stop()
	select {
	case <-doneCtx.Done():
	case <-shutdownCtx.Done():
		r.log.Warn().Msg("shutdown timeout exceeded while waiting for jobs")
	}
	r.log.Info().Msg("job runner stopped")
}
