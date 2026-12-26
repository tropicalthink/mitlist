package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	zlog "github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/api/handlers"
	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/observability"
	"github.com/mitlist-app/mitlist/internal/people"
	"github.com/mitlist-app/mitlist/internal/pushrelay"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/selfhost"
	"github.com/mitlist-app/mitlist/internal/server"
	"github.com/mitlist-app/mitlist/internal/services"
	appcheckservice "github.com/mitlist-app/mitlist/internal/services/appcheck"
	turnstileservice "github.com/mitlist-app/mitlist/internal/services/turnstile"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// version is the build version reported to Sentry/GlitchTip as the release.
// Override at build time with: -ldflags="-X main.version=$VERSION".
// A SENTRY_RELEASE env var takes precedence over this at runtime.
var version = "dev"

const notStarted = "mitlist could not start."

func main() {
	// A self-host's container starts as root and becomes an ordinary user
	// here; anywhere else this does nothing.
	if err := selfhost.LeaveRoot(); err != nil {
		selfhost.ExplainStart(err).Print(os.Stderr, notStarted)
		os.Exit(1)
	}
	// The hosted service runs the push relay for self-hosts from this image too.
	if len(os.Args) == 2 && os.Args[1] == "push-relay" {
		log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
		if err := pushrelay.Run(log); err != nil {
			log.Error("push relay stopped", "err", err)
			os.Exit(1)
		}
		return
	}
	// "mitlist doctor", "mitlist backup" and the like.
	if code, ran := selfhost.RunCommand(os.Args[1:], version, os.Stdout); ran {
		os.Exit(code)
	}

	// -check-config loads and validates configuration, then exits. It touches
	// no database, no network and no state, so a host can run it against the
	// real environment of an image it is about to deploy and find out whether
	// that image would boot — while the previous one is still serving.
	//
	// Two production crash-loops on 2026-08-21 are the reason it exists:
	// nothing verified that a newly built image could start until it had
	// already replaced a working one.
	fitMemory()
	checkConfig := flag.Bool("check-config", false, "validate configuration and exit")
	flag.Parse()

	keysMade, err := selfhost.PrepareEnv()
	if err != nil {
		selfhost.ExplainStart(err).Print(os.Stderr, notStarted)
		os.Exit(1)
	}
	cfg, err := config.Load()
	if err != nil {
		os.Stderr.WriteString("failed to load config: " + err.Error() + "\n")
		selfhost.ExplainStart(err).Print(os.Stderr, notStarted)
		os.Exit(1)
	}
	if *checkConfig {
		os.Stdout.WriteString("config ok (" + cfg.Environment + ")\n")
		os.Exit(0)
	}
	cfg.LogMasked()

	// Initialize error reporting before the logger so the logger's Sentry bridge
	// can attach to a live client.
	flushSentry, sentryOn, sentryErr := observability.Init(cfg, version)
	defer flushSentry()

	logOpts := []logger.Option{logger.WithLevel(cfg.LogLevel)}
	if sentryOn {
		logOpts = append(logOpts, logger.WithSentryBridge())
	}
	log := logger.New(cfg.Environment, logOpts...)
	// What logs through zerolog's own logger is as much ours: without this an
	// error there reached no one.
	zlog.Logger = log.Logger
	cfg.LogIntegrationStatus()
	if sentryErr != nil {
		log.Warn().Err(sentryErr).Msg("sentry initialization failed; continuing without error reporting")
	}

	if len(keysMade) > 0 {
		log.Info().Strs("made", keysMade).Msg("made this server's own keys")
	}

	pool, err := db.New(cfg)
	if err != nil {
		selfhost.ExplainStart(err).Print(os.Stderr, notStarted)
		log.Fatal().Err(err).Msg("failed to connect to database")
	}
	defer db.Close(pool)

	host := selfhost.New(cfg, version)
	if cfg.RunMigrationsOnStartup {
		if made, err := host.BackUpBeforeUpdate(context.Background()); err != nil {
			problem := selfhost.ExplainStart(err)
			if made == nil && cfg.BackupPath != "" && !errors.As(err, new(*selfhost.DatabaseNewerError)) {
				problem.Fix += " To update without a backup, set BACKUP_BEFORE_UPDATE=false in .env."
			}
			log.Error().Err(err).Msg("not updating the database")
			problem.Print(os.Stderr, notStarted)
			os.Exit(1)
		} else if made != nil {
			log.Warn().Str("file", made.Path).Msg("backed the database up before updating it")
		}
		err := db.RunMigrations(cfg, log)
		// A database still starting, or failing over, is not a broken
		// migration: keep trying instead of staying down.
		for try := 0; err != nil && api.Unavailable(err) && try < 60; try++ {
			log.Warn().Err(err).Msg("database not ready for migrations; trying again")
			time.Sleep(5 * time.Second)
			err = db.RunMigrations(cfg, log)
		}
		if err != nil {
			// Wait before exiting so this error stays the last line in the
			// log instead of scrolling away under restart attempts.
			log.Error().Err(err).Msg("failed to run startup migrations; exiting in 5 minutes")
			selfhost.ExplainStart(err).Print(os.Stderr, notStarted)
			time.Sleep(5 * time.Minute)
			log.Fatal().Err(err).Msg("failed to run startup migrations")
		}
	}
	{
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
		db.BackfillSplitsGroupID(ctx, pool, log)
		db.BackfillUntypedLists(ctx, pool, log)
		cancel()
	}

	cnt := container.New(cfg, pool, log)
	// Home screen widgets refresh when the household changes (plans/047).
	cnt.SSEHub().OnPublish(cnt.WidgetRefreshNotifier().Observe)

	runner := jobs.NewRunnerWithDispatcher(pool, cnt.NotificationService(), log)
	runner.EnableSentryMonitoring(sentryOn)
	runner.SetHub(cnt.SSEHub())
	runner.SetAbandonedHouseholdMode(jobs.ParseAbandonedHouseholdMode(cfg.AbandonedHouseholdCleanup))
	runner.RegisterAll()
	uploadsLog := runner.Log("attachment-cleanup")
	runner.RegisterAttachmentCleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		cleaned, err := cnt.AttachmentService().CleanupExpiredUploads(ctx)
		if err != nil {
			uploadsLog.Error().Err(err).Msg("attachment cleanup failed")
			return
		}
		if cleaned > 0 {
			log.Info().Int("cleaned", cleaned).Msg("expired attachments cleaned")
		}
	})
	// Onboarding tips need a working unsubscribe link, and that link points at
	// this API's public origin. Without PUBLIC_API_URL the series stays off
	// rather than sending mail nobody can opt out of. A self-host without an
	// email provider skips both series instead of failing every run.
	if cfg.OnboardingEmailsEnabled && cfg.PublicAPIURL != "" && cfg.EmailConfigured() {
		runner.RegisterOnboardingTips(jobs.NewOnboardingTips(pool, cnt.Mail(), cfg.SecretKey, cfg.FrontendURL, cfg.PublicAPIURL, cfg.APIPrefix, runner.Log("onboarding-tips")))
	} else {
		tips := log.Info()
		if cfg.OnboardingEmailsEnabled && cfg.EmailConfigured() {
			tips = log.Warn() // wanted, and PUBLIC_API_URL is missing
		}
		tips.Bool("enabled", cfg.OnboardingEmailsEnabled).Bool("public_api_url_set", cfg.PublicAPIURL != "").Bool("email_configured", cfg.EmailConfigured()).Msg("onboarding tips disabled")
	}
	if cfg.ReengagementEmailsEnabled && cfg.PublicAPIURL != "" && cfg.EmailConfigured() {
		runner.RegisterReengagement(jobs.NewReengagement(pool, cnt.Mail(), cfg.SecretKey, cfg.FrontendURL, cfg.PublicAPIURL, cfg.APIPrefix, runner.Log("reengagement")))
	} else {
		checkIn := log.Info()
		if cfg.ReengagementEmailsEnabled && cfg.EmailConfigured() {
			checkIn = log.Warn()
		}
		checkIn.Bool("enabled", cfg.ReengagementEmailsEnabled).Bool("public_api_url_set", cfg.PublicAPIURL != "").Bool("email_configured", cfg.EmailConfigured()).Msg("reengagement emails disabled")
	}
	runner.RegisterExternalCalendarRefresh(jobs.NewExternalCalendarRefresh(cnt.ExternalCalendarService(), runner.Log("external-calendar-refresh")))
	if cnt.BillingService().WebBillingEnabled() {
		billingLog := runner.Log("billing-stop-deleted")
		runner.RegisterBillingStop(func() {
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
			defer cancel()
			if err := cnt.BillingService().StopBillingOfDeletedAccounts(ctx); err != nil {
				billingLog.Error().Err(err).Msg("stop billing of deleted accounts")
			}
		})
	}
	if numbers := people.NewNumbers(cfg, pool, runner.Log("daily-numbers")); numbers != nil {
		runner.RegisterDailyNumbers(numbers.Run)
	}
	pruneLog := runner.Log("billing-webhook-prune")
	runner.RegisterBillingWebhookPrune(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		pruned, err := cnt.BillingService().PruneWebhookEvents(ctx)
		if err != nil {
			pruneLog.Error().Err(err).Msg("prune billing webhook events")
			return
		}
		if pruned > 0 {
			log.Info().Int64("pruned", pruned).Msg("billing webhook events pruned")
		}
	})
	runner.Start()

	stopWatching := startWatching(cfg, cnt, pool, host, log)

	srv := server.New(cfg, cnt, runner)
	srv.AtDrain(stopWatching)

	if err := registerRoutes(srv, cfg, cnt, pool); err != nil {
		log.Fatal().Err(err).Msg("failed to register routes")
	}

	if err := srv.Run(); err != nil {
		log.Fatal().Err(err).Msg("server shutdown error")
	}
}

// registerRoutes mounts every route the API serves on srv's router. Tests
// call it to reach the whole route table as production builds it.
func registerRoutes(srv *server.Server, cfg *config.Config, cnt *container.Container, pool *pgxpool.Pool) error {
	healthHandler := handlers.NewHealthHandler(pool)
	srv.Router().Get("/healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	srv.Router().Get("/readyz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		if err := pool.Ping(ctx); err != nil {
			http.Error(w, "db not ready", http.StatusServiceUnavailable)
			return
		}
		w.WriteHeader(http.StatusOK)
	})
	srv.Router().Mount("/internal/health", healthHandler)

	// Polar billing webhook. Public (signature-verified, not JWT-gated) since
	// Polar calls this directly.
	polarWebhookHandler, err := handlers.NewPolarWebhookHandler(cfg, cnt.BillingService(), cnt.Logger())
	if err != nil {
		return fmt.Errorf("initialize polar webhook handler: %w", err)
	}
	polarWebhookHandler.RegisterRoutes(srv.Router())

	// Store IAP notifications (Apple ASSN V2, Google RTDN). Public: the stores
	// call these directly. Apple payloads are signed JWS; Google notifications
	// are re-verified against the Play API inside the billing service.
	handlers.NewIAPWebhookHandler(
		cnt.BillingService(), cnt.Logger(),
		cfg.GooglePubSubAudience,
		cfg.GooglePubSubServiceAccount,
	).RegisterRoutes(srv.Router())

	// Operational endpoints, admin-guarded (IP allowlist via DEBUG_ALLOWLIST or
	// HTTP Basic via ADMIN_USER/ADMIN_PASS). pprof and debug wrap AdminGuard
	// internally; metrics is wrapped here.
	srv.Router().Handle("/metrics", handlers.AdminGuard(handlers.NewMetricsHandler()))
	// For monitoring: 503 while something outside, a job or a way in is
	// down. Apart from /healthz and /readyz on purpose, which decide traffic
	// and restarts: those must stay green when a mail provider is not.
	srv.Router().Method(http.MethodGet, "/internal/outages", handlers.AdminGuard(handlers.NewOutagesHandler(pool)))
	srv.Router().Mount("/debug/pprof", handlers.NewPprofHandler())
	srv.Router().Mount("/internal/debug", handlers.NewDebugHandler(cfg, srv.Router()).Routes())

	// Canonicalize legacy/API invite URLs to the Flutter web app. The app host
	// serves the same /join/<code> route to browsers and is covered by the native
	// association files for Android App Links and iOS Universal Links.
	srv.Router().Get("/join/{code}", func(w http.ResponseWriter, r *http.Request) {
		code := chi.URLParam(r, "code")
		if len(code) < 4 {
			http.Error(w, "invalid invite code", http.StatusBadRequest)
			return
		}
		target := strings.TrimRight(cfg.FrontendURL, "/") + "/join/" + url.PathEscape(code)
		http.Redirect(w, r, target, http.StatusFound)
	})

	// Same canonicalization as /join above, for recipe share links.
	srv.Router().Get("/r/{token}", func(w http.ResponseWriter, r *http.Request) {
		token := chi.URLParam(r, "token")
		if len(token) < 8 {
			http.Error(w, "invalid share link", http.StatusBadRequest)
			return
		}
		target := strings.TrimRight(cfg.FrontendURL, "/") + "/r/" + url.PathEscape(token)
		http.Redirect(w, r, target, http.StatusFound)
	})

	appCheckVerifier, err := appcheckservice.New(cfg)
	if err != nil {
		return fmt.Errorf("initialize Firebase App Check verifier: %w", err)
	}
	authHandler := handlers.NewAuthHandler(cfg, cnt.UserService(), cnt.GuestService(), cnt.OAuthService(), cnt.JWT(), appCheckVerifier)
	authHandler.SetIntegrationCredentialService(cnt.IntegrationCredentialService())
	// Web guest creation attests with Turnstile instead of App Check. Absent
	// TURNSTILE_SECRET_KEY the verifier is simply disabled, which is what a
	// self-hosted deployment wants. The same verifier guards landing-page
	// testing signups.
	turnstileVerifier := turnstileservice.New(cfg)
	authHandler.SetTurnstileVerifier(turnstileVerifier)
	authHandler.SetSignupPolicy(cnt.SignupPolicy())
	authHandler.SetHandover(cnt.HandoverService())
	authHandler.SetDataExport(repositories.NewDataExportRepository(cnt.DB()))
	var mountErr error
	srv.Router().Route(cfg.APIPrefix+"/v1", func(r chi.Router) {
		r.Use(middleware.Deadline(middleware.RequestDeadline))
		authHandler.RegisterRoutes(r)
		// Unsubscribe from the tips series: the token in the link is the
		// credential, so this works from any mail client without a session.
		handlers.NewEmailUnsubscribeHandler(cfg, cnt.UserRepo()).RegisterRoutes(r)

		// Local-disk file storage (STORAGE_LOCAL_PATH, self-hosts without
		// S3): the presigned-style PUT/GET URLs the attachment endpoints hand
		// out point here. Public: the HMAC signature in the query is the
		// credential, as with an S3 presigned URL.
		if local := cnt.Storage().Local(); local != nil {
			local.RegisterRoutes(r)
		}

		// A self-host asks itself whether its public address and live updates
		// work; to an unsigned request the route does not exist.
		if cfg.ServerStatus {
			r.Get("/server/probe", selfhost.New(cfg, version).ServeProbe)
		}

		// Who uses this server, for the studio's back office. Not there
		// unless STAFFROOM_PUBLIC_KEY is set.
		if mountErr = people.Mount(r, cfg, cnt.DB(), cnt.UserService(), cnt.JWT(), repositories.NewAuthRepository(cnt.DB())); mountErr != nil {
			return
		}

		// Public configuration endpoints
		r.Get("/vapid", handlers.NewVAPIDHandler(cfg).ServeHTTP)

		// Recipe share links resolve without authentication: the token is the
		// credential, and a recipient who does not have the app has no session.
		// Read-only — saving a shared recipe is authenticated, and lives on the
		// protected recipe handler.
		handlers.ShareLinkBaseURL = cfg.FrontendURL
		r.Get("/shared-recipes/{token}", handlers.NewRecipeHandler(cnt.RecipeService(), nil).GetSharedRecipe)

		// Invite previews for signed-out recipients ("Sam invited you to Flat
		// 3B", plans/048 stage 7): the code is the credential. Rate-limited
		// per IP inside the handler.
		handlers.NewGroupHandler(cnt.GroupService()).RegisterPublicRoutes(r)

		// OAuth (public initiation + callback)
		oauthHandler := handlers.NewOAuthHandler(cfg, cnt.OAuthService())
		oauthHandler.SetSignupPolicy(cnt.SignupPolicy())
		oauthHandler.SetSessionKeeper(cnt.JWT())
		oauthHandler.SetEmailDown(cnt.UserService().EmailDown)
		r.Get("/oauth/providers", oauthHandler.GetProviders)
		r.Get("/oauth/google", oauthHandler.GetGoogle)
		r.With(oauthHandler.WithSignupInvite).Get("/oauth/google/callback", oauthHandler.GetGoogleCallback)
		r.With(oauthHandler.WithSignupInvite).Post("/oauth/google/callback", oauthHandler.PostGoogleCallback)
		r.Get("/oauth/apple", oauthHandler.GetApple)
		r.With(oauthHandler.WithSignupInvite).Get("/oauth/apple/callback", oauthHandler.GetAppleCallback)
		r.With(oauthHandler.WithSignupInvite).Post("/oauth/apple/callback", oauthHandler.PostAppleCallback)
		r.Post("/oauth/handoff/exchange", oauthHandler.ExchangeHandoff)

		// First-party product events (plans/048 stage 8). Public: pre-signup
		// events carry only the app's install id; a session, when present,
		// attributes them to the user. The handler rate-limits per sender.
		r.Group(func(r chi.Router) {
			r.Use(middleware.OptionalAuth(cnt.JWT(), cnt.UserService()))
			handlers.NewProductEventHandler(cnt.ProductEventService()).RegisterRoutes(r)
		})

		// SSE (Server-Sent Events) — auth handled inside the handler to skip UserRateLimit
		sseHandler := handlers.NewSSEHandler(cnt.SSEHub(), cnt.JWT(), cnt.UserService(), cnt.GroupRepo(), cnt.IntegrationCredentialService())
		sseHandler.RegisterRoutes(r)

		// Protected feature routes
		r.Group(func(r chi.Router) {
			r.Use(middleware.Together)
			r.Use(middleware.AuthWithCredentials(cnt.JWT(), cnt.UserService(), cnt.IntegrationCredentialService()))
			r.Use(middleware.UserRateLimit())
			idempotency := middleware.Idempotency(cnt.DB())
			r.Use(idempotency)

			signedIn := func(r chi.Router) {
				// How the server is doing, for its owner only (self-host)
				if cfg.ServerStatus {
					handlers.NewServerStatusHandler(selfhost.New(cfg, version), cnt.Pool()).RegisterRoutes(r)
				}

				// Notifications
				notificationHandler := handlers.NewNotificationHandler(cnt.NotificationService())
				notificationHandler.RegisterRoutes(r)
				// A list's "Notify me" in big households (plans/067).
				handlers.NewListFollowHandler(repositories.NewListFollowRepository(cnt.DB())).RegisterRoutes(r)

				// Activity logs
				activityHandler := handlers.NewActivityHandler(cnt.ActivityService())
				activityHandler.RegisterRoutes(r)

				// Sections of a big household: floors, kitchens (plans/064)
				sections := services.NewSectionService(
					repositories.NewSectionRepository(cnt.DB()), cnt.GroupRepo(), cnt.SSEHub(),
				)
				// Anyone edits sections (D-82); each edit is a feed line.
				handlers.NewSectionHandler(sections).RegisterRoutes(r)

				// Initial Home payload (group, activity, pinwall, and today's meals)
				homeHandler := handlers.NewHomeHandler(cnt.HomeService())
				homeHandler.RegisterRoutes(r)

				// Home screen widgets (snapshot; their writes use the list and
				// chore routes below, narrowed by the auth middleware)
				widgetHandler := handlers.NewWidgetHandler(cnt.WidgetService(), cnt.WidgetDeviceRepo())
				widgetHandler.RegisterRoutes(r)

				// Weekly summary
				weeklySummaryHandler := handlers.NewWeeklySummaryHandler(cnt.WeeklySummaryService())
				weeklySummaryHandler.RegisterRoutes(r)

				// Pinwall
				pinwallHandler := handlers.NewPinwallHandler(cnt.PinwallService())
				pinwallHandler.RegisterRoutes(r)

				pinwallMediaHandler := handlers.NewPinwallMediaHandler(cnt.PinwallMediaService())
				pinwallMediaHandler.RegisterRoutes(r)

				// Attachments
				attachmentHandler := handlers.NewAttachmentHandler(cnt.AttachmentService())
				attachmentHandler.RegisterRoutes(r)

				// Groups
				groupHandler := handlers.NewGroupHandler(cnt.GroupService())
				groupHandler.RegisterRoutes(r)
				// "That was me" (plans/071, D-83)
				handlers.NewMemberClaimHandler(cnt.MemberClaimService()).RegisterRoutes(r)

				// Billing (household premium)
				billingHandler := handlers.NewBillingHandler(cnt.BillingService())
				billingHandler.RegisterRoutes(r)

				// Lists
				listHandler := handlers.NewListHandler(cnt.ListService(), cnt.FinanceService())
				listItemPhotoHandler := handlers.NewListItemPhotoHandler(cnt.ListItemPhotoService())
				listHandler.RegisterRoutes(r)
				handlers.NewListOpsHandler(listHandler, cfg.APIPrefix+"/v1", cnt.DB(), idempotency).RegisterRoutes(r)
				// "Sam is shopping now": held in the SSE hub's memory, never stored
				handlers.NewShoppingPresenceHandler(services.NewShoppingPresenceService(cnt.ListRepo(), cnt.GroupRepo(), cnt.SSEHub())).RegisterRoutes(r)
				listItemPhotoHandler.RegisterRoutes(r)

				// Chore templates
				templateHandler := handlers.NewTemplateHandler(cnt.TemplateService())
				templateHandler.RegisterRoutes(r)

				// Chores
				choreHandler := handlers.NewChoreHandler(cnt.ChoreService())
				choreHandler.RegisterRoutes(r)

				// Finance
				financeHandler := handlers.NewFinanceHandler(cnt.FinanceService())
				receiptHandler := handlers.NewExpenseReceiptHandler(cnt.ExpenseReceiptService())
				financeHandler.RegisterRoutes(r)
				receiptHandler.RegisterRoutes(r)

				// FX rate advisory (opt-in; disabled when FX_RATE_API_URL is unset)
				fxHandler := handlers.NewFxHandler(cnt.FxService())
				fxHandler.RegisterRoutes(r)

				// Recipes
				recipeScrapeSvc := services.NewRecipeScrapingService()
				recipeHandler := handlers.NewRecipeHandler(cnt.RecipeService(), recipeScrapeSvc, cnt.ListService())
				recipeHandler.SetCookService(cnt.RecipeCookService())
				recipeHandler.RegisterRoutes(r)

				// Meal Plans
				mealPlanHandler := handlers.NewMealPlanHandler(cnt.MealPlanService())
				mealPlanHandler.RegisterRoutes(r)

				// Calendar
				calendarHandler := handlers.NewCalendarHandler(cnt.CalendarService())
				calendarHandler.RegisterRoutes(r)

				// Members' synced calendars shared with their households
				// (interactive sessions only, enforced inside)
				handlers.NewExternalCalendarHandler(cnt.ExternalCalendarService()).RegisterRoutes(r)

				// Grocery graph sync
				groceryHandler := handlers.NewGroceryHandler(cnt.GroceryService())
				groceryHandler.RegisterRoutes(r)

				// Share Target
				shareHandler := handlers.NewShareHandler(cnt.ShareService())
				shareHandler.RegisterRoutes(r)
			}
			signedIn(r)
			// The same routes again, for the reads of one moment in one request.
			reads := chi.NewRouter()
			signedIn(reads)
			reads.Get("/oauth/providers", oauthHandler.GetProviders)
			reads.Get("/auth/me", authHandler.GetMe)
			handlers.NewReadsHandler(reads, cfg.APIPrefix+"/v1").RegisterRoutes(r)
		})
	})
	return mountErr
}
