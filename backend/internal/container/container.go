package container

import (
	"context"
	"sync"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/pushrelay"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	appstoresvc "github.com/mitlist-app/mitlist/internal/services/appstore"
	fxsvc "github.com/mitlist-app/mitlist/internal/services/fx"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
	mailservice "github.com/mitlist-app/mitlist/internal/services/mail"
	oauthclient "github.com/mitlist-app/mitlist/internal/services/oauth"
	passwordservice "github.com/mitlist-app/mitlist/internal/services/password"
	playstoresvc "github.com/mitlist-app/mitlist/internal/services/playstore"
	polarsvc "github.com/mitlist-app/mitlist/internal/services/polar"
	pushservice "github.com/mitlist-app/mitlist/internal/services/push"
	storagesvc "github.com/mitlist-app/mitlist/internal/services/storage"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Container owns application infrastructure and lazily-created singletons.
type Container struct {
	cfg    *config.Config
	db     *trip.DB
	logger *logger.Logger

	lettersOnce lettersOnce

	passwordOnce    sync.Once
	passwordService *passwordservice.Service

	jwtOnce    sync.Once
	jwtService *jwtservice.Service

	mailOnce    sync.Once
	mailService *mailservice.Service

	pushOnce    sync.Once
	pushService *pushservice.Service

	pushRelayOnce sync.Once
	pushRelay     *pushrelay.Client

	storageOnce    sync.Once
	storageService *storagesvc.Service

	userRepoOnce sync.Once
	userRepo     *repositories.UserRepository

	authRepoOnce sync.Once
	authRepo     *repositories.AuthRepository

	integrationCredentialRepoOnce sync.Once
	integrationCredentialRepo     *repositories.IntegrationCredentialRepository

	groupRepoOnce sync.Once
	groupRepo     *repositories.GroupRepository

	listRepoOnce sync.Once
	listRepo     *repositories.ListRepository

	templateRepoOnce sync.Once
	templateRepo     *repositories.TemplateRepository

	choreRepoOnce sync.Once
	choreRepo     *repositories.ChoreRepository

	financeRepoOnce sync.Once
	financeRepo     *repositories.FinanceRepo

	recipeRepoOnce sync.Once
	recipeRepo     *repositories.RecipeRepo

	mealPlanRepoOnce sync.Once
	mealPlanRepo     *repositories.MealPlanRepo

	notificationRepoOnce sync.Once
	notificationRepo     *repositories.NotificationRepository

	activityRepoOnce sync.Once
	activityRepo     *repositories.ActivityRepository

	weeklySummaryRepoOnce sync.Once
	weeklySummaryRepo     *repositories.WeeklySummaryRepository

	pinwallRepoOnce sync.Once
	pinwallRepo     *repositories.PinwallRepository

	attachmentRepoOnce sync.Once
	attachmentRepo     *repositories.AttachmentRepository

	expenseAttachmentRepoOnce sync.Once
	expenseAttachmentRepo     *repositories.ExpenseAttachmentRepository

	pinwallAttachmentRepoOnce sync.Once
	pinwallAttachmentRepo     *repositories.PinwallAttachmentRepository

	listItemAttachmentRepoOnce sync.Once
	listItemAttachmentRepo     *repositories.ListItemAttachmentRepository

	userServiceOnce sync.Once
	userService     *services.UserService

	groupServiceOnce sync.Once
	memberClaimOnce  sync.Once
	memberClaim      *services.MemberClaimService
	groupService     *services.GroupService

	googleClientOnce sync.Once
	googleClient     *oauthclient.GoogleClient

	appleClientOnce sync.Once
	appleClient     *oauthclient.AppleClient

	guestServiceOnce sync.Once
	guestService     *services.GuestService

	oauthServiceOnce sync.Once
	oauthService     *services.OAuthService

	integrationCredentialServiceOnce sync.Once
	integrationCredentialService     *services.IntegrationCredentialService

	listServiceOnce sync.Once
	listService     *services.ListService

	signupPolicyOnce     sync.Once
	inviteGuessGuardOnce sync.Once
	signupPolicy         *services.SignupPolicy
	inviteGuessGuard     *services.InviteGuessGuard
	templateServiceOnce  sync.Once
	templateService      *services.TemplateService

	choreServiceOnce sync.Once
	choreService     *services.ChoreService

	financeServiceOnce sync.Once
	financeService     *services.FinanceService

	recipeServiceOnce sync.Once
	recipeService     *services.RecipeService

	mealPlanServiceOnce sync.Once
	mealPlanService     *services.MealPlanService

	calendarServiceOnce sync.Once
	calendarService     *services.CalendarService

	externalCalendarServiceOnce sync.Once
	externalCalendarService     *services.ExternalCalendarService

	shareServiceOnce sync.Once
	shareService     *services.ShareService

	activityServiceOnce sync.Once
	activityService     *services.ActivityService

	homeServiceOnce sync.Once
	homeService     *services.HomeService

	widgetServiceOnce sync.Once
	widgetService     *services.WidgetService

	widgetDeviceRepoOnce sync.Once
	widgetDeviceRepo     *repositories.WidgetDeviceRepository

	productEventServiceOnce sync.Once
	productEventService     *services.ProductEventService

	widgetRefreshOnce sync.Once
	widgetRefresh     *services.WidgetRefreshNotifier

	weeklySummaryServiceOnce sync.Once
	weeklySummaryService     *services.WeeklySummaryService

	notificationServiceOnce sync.Once
	notificationService     *services.NotificationService

	pinwallServiceOnce sync.Once
	pinwallService     *services.PinwallService

	attachmentServiceOnce sync.Once
	attachmentService     *services.AttachmentService

	expenseReceiptServiceOnce sync.Once
	expenseReceiptService     *services.ExpenseReceiptService

	pinwallMediaServiceOnce sync.Once
	pinwallMediaService     *services.PinwallMediaService

	listItemPhotoServiceOnce sync.Once
	listItemPhotoService     *services.ListItemPhotoService

	groceryRepoOnce sync.Once
	groceryRepo     *repositories.GroceryRepository

	groceryServiceOnce sync.Once
	groceryService     *services.GroceryService

	fxServiceOnce sync.Once
	fxService     *fxsvc.RateService

	billingRepoOnce sync.Once
	billingRepo     *repositories.BillingRepository

	polarClientOnce sync.Once
	polarClient     *polarsvc.Client

	appleIAPClientOnce sync.Once
	appleIAPClient     *appstoresvc.Client

	googleIAPClientOnce sync.Once
	googleIAPClient     *playstoresvc.Client

	billingServiceOnce sync.Once
	billingService     *services.BillingService

	sseHubOnce sync.Once
	sseHub     *sse.Hub
}

// New wires shared infrastructure into a dependency container.
func New(cfg *config.Config, dbPool *pgxpool.Pool, log *logger.Logger) *Container {
	c := &Container{cfg: cfg, logger: log}
	if dbPool != nil {
		c.db = trip.New(dbPool)
	}
	return c
}

// DB returns the database as repositories use it: the pool, with queries that
// can travel together.
func (c *Container) DB() *trip.DB {
	return c.db
}

// Pool returns the PostgreSQL connection pool itself.
func (c *Container) Pool() *pgxpool.Pool {
	if c.db == nil {
		return nil
	}
	return c.db.Pool()
}

// Logger returns the application logger.
func (c *Container) Logger() *logger.Logger {
	return c.logger
}

// Password returns the singleton password service.
func (c *Container) Password() *passwordservice.Service {
	c.passwordOnce.Do(func() {
		c.passwordService = passwordservice.New()
	})
	return c.passwordService
}

// JWT returns the singleton JWT service.
func (c *Container) JWT() *jwtservice.Service {
	c.jwtOnce.Do(func() {
		c.jwtService = jwtservice.New(c.cfg, c.Pool())
	})
	return c.jwtService
}

// Mail returns the singleton mail service.
func (c *Container) Mail() *mailservice.Service {
	c.mailOnce.Do(func() {
		c.mailService = mailservice.New(c.cfg, c.logger)
	})
	return c.mailService
}

// Push returns the singleton push notification service.
func (c *Container) Push() *pushservice.Service {
	c.pushOnce.Do(func() {
		c.pushService = pushservice.New(c.cfg, c.logger, c.AuthRepo(), c.GroupRepo(), c.NotificationRepo(), c.mobilePush())
	})
	return c.pushService
}

// PushRelay returns the push relay client, or nil when PUSH_RELAY_URL is
// not set (or is unusable, which is logged).
func (c *Container) PushRelay() *pushrelay.Client {
	c.pushRelayOnce.Do(func() {
		if c.cfg.PushRelayURL == "" {
			return
		}
		client, err := pushrelay.NewClient(c.cfg.PushRelayURL, c.cfg.SecretKey)
		if err != nil {
			c.logger.Warn().Err(err).Msg("push relay is misconfigured; mobile push is off")
			watch.Here().Broken(watch.PushRelay, err)
			return
		}
		if c.cfg.FirebaseServiceAccount != "" || c.cfg.APNSKeyP8 != "" {
			c.logger.Warn().Msg("PUSH_RELAY_URL is set: phones and widgets get pushes through the relay, not FIREBASE_* or APNS_*")
		}
		c.logger.Info().Str("instance", client.InstanceID()).Msg("mobile push goes through the push relay")
		c.pushRelay = client
	})
	return c.pushRelay
}

// mobilePush is how pushes reach phones: the relay when PUSH_RELAY_URL is
// set, else FCM with this server's own Firebase project, else nothing.
func (c *Container) mobilePush() pushservice.MobileSender {
	if c.cfg.PushRelayURL != "" {
		if relay := c.PushRelay(); relay != nil {
			return relay
		}
		return nil
	}
	return pushservice.NewDirectFCM(c.cfg.FirebaseProjectID, c.cfg.FirebaseServiceAccount)
}

// Storage returns the singleton S3-compatible storage service.
func (c *Container) Storage() *storagesvc.Service {
	c.storageOnce.Do(func() {
		c.storageService = storagesvc.New(c.cfg)
	})
	return c.storageService
}

// UserRepo returns the singleton user repository.
func (c *Container) UserRepo() *repositories.UserRepository {
	c.userRepoOnce.Do(func() {
		c.userRepo = repositories.NewUserRepository(c.db)
	})
	return c.userRepo
}

// AuthRepo returns the singleton auth repository.
func (c *Container) AuthRepo() *repositories.AuthRepository {
	c.authRepoOnce.Do(func() {
		c.authRepo = repositories.NewAuthRepository(c.db)
	})
	return c.authRepo
}

// IntegrationCredentialRepo returns the singleton integration credential repository.
func (c *Container) IntegrationCredentialRepo() *repositories.IntegrationCredentialRepository {
	c.integrationCredentialRepoOnce.Do(func() {
		c.integrationCredentialRepo = repositories.NewIntegrationCredentialRepository(c.db)
	})
	return c.integrationCredentialRepo
}

// GroupRepo returns the singleton group repository.
func (c *Container) GroupRepo() *repositories.GroupRepository {
	c.groupRepoOnce.Do(func() {
		c.groupRepo = repositories.NewGroupRepository(c.db)
	})
	return c.groupRepo
}

// ListRepo returns the singleton list repository.
func (c *Container) ListRepo() *repositories.ListRepository {
	c.listRepoOnce.Do(func() {
		c.listRepo = repositories.NewListRepository(c.db)
	})
	return c.listRepo
}

// TemplateRepo returns the singleton template repository.
func (c *Container) TemplateRepo() *repositories.TemplateRepository {
	c.templateRepoOnce.Do(func() {
		c.templateRepo = repositories.NewTemplateRepository(c.db)
	})
	return c.templateRepo
}

// ChoreRepo returns the singleton chore repository.
func (c *Container) ChoreRepo() *repositories.ChoreRepository {
	c.choreRepoOnce.Do(func() {
		c.choreRepo = repositories.NewChoreRepository(c.db)
	})
	return c.choreRepo
}

// FinanceRepo returns the singleton finance repository.
func (c *Container) FinanceRepo() *repositories.FinanceRepo {
	c.financeRepoOnce.Do(func() {
		c.financeRepo = repositories.NewFinanceRepo(c.db)
	})
	return c.financeRepo
}

// RecipeRepo returns the singleton recipe repository.
func (c *Container) RecipeRepo() *repositories.RecipeRepo {
	c.recipeRepoOnce.Do(func() {
		c.recipeRepo = repositories.NewRecipeRepo(c.db)
	})
	return c.recipeRepo
}

// MealPlanRepo returns the singleton meal plan repository.
func (c *Container) MealPlanRepo() *repositories.MealPlanRepo {
	c.mealPlanRepoOnce.Do(func() {
		c.mealPlanRepo = repositories.NewMealPlanRepo(c.db)
	})
	return c.mealPlanRepo
}

// NotificationRepo returns the singleton notification repository.
func (c *Container) NotificationRepo() *repositories.NotificationRepository {
	c.notificationRepoOnce.Do(func() {
		c.notificationRepo = repositories.NewNotificationRepository(c.db)
	})
	return c.notificationRepo
}

// ActivityRepo returns the singleton activity log repository.
func (c *Container) ActivityRepo() *repositories.ActivityRepository {
	c.activityRepoOnce.Do(func() {
		c.activityRepo = repositories.NewActivityRepository(c.db)
	})
	return c.activityRepo
}

// WeeklySummaryRepo returns the singleton weekly summary repository.
func (c *Container) WeeklySummaryRepo() *repositories.WeeklySummaryRepository {
	c.weeklySummaryRepoOnce.Do(func() {
		c.weeklySummaryRepo = repositories.NewWeeklySummaryRepository(c.db)
	})
	return c.weeklySummaryRepo
}

// PinwallRepo returns the singleton pinwall repository.
func (c *Container) PinwallRepo() *repositories.PinwallRepository {
	c.pinwallRepoOnce.Do(func() {
		c.pinwallRepo = repositories.NewPinwallRepository(c.db)
	})
	return c.pinwallRepo
}

// AttachmentRepo returns the singleton attachment repository.
func (c *Container) AttachmentRepo() *repositories.AttachmentRepository {
	c.attachmentRepoOnce.Do(func() {
		c.attachmentRepo = repositories.NewAttachmentRepository(c.db)
	})
	return c.attachmentRepo
}

func (c *Container) ExpenseAttachmentRepo() *repositories.ExpenseAttachmentRepository {
	c.expenseAttachmentRepoOnce.Do(func() {
		c.expenseAttachmentRepo = repositories.NewExpenseAttachmentRepository(c.db)
	})
	return c.expenseAttachmentRepo
}

func (c *Container) PinwallAttachmentRepo() *repositories.PinwallAttachmentRepository {
	c.pinwallAttachmentRepoOnce.Do(func() {
		c.pinwallAttachmentRepo = repositories.NewPinwallAttachmentRepository(c.db)
	})
	return c.pinwallAttachmentRepo
}

func (c *Container) ListItemAttachmentRepo() *repositories.ListItemAttachmentRepository {
	c.listItemAttachmentRepoOnce.Do(func() {
		c.listItemAttachmentRepo = repositories.NewListItemAttachmentRepository(c.db)
	})
	return c.listItemAttachmentRepo
}

// UserService returns the singleton user service.
func (c *Container) UserService() *services.UserService {
	c.userServiceOnce.Do(func() {
		c.userService = services.NewUserService(c.UserRepo(), c.AuthRepo(), c.JWT(), c.Password())
		c.userService.SetLetters(c.Letters())
		c.userService.SetEmailConfigured(c.cfg.EmailConfigured())
		c.userService.SetBillingStopper(c.BillingService())
		c.userService.SetHub(c.SSEHub())
		c.userService.SetSignupPolicy(c.SignupPolicy())
	})
	return c.userService
}

// SignupPolicy returns who may create a new account (SIGNUP_MODE).
func (c *Container) SignupPolicy() *services.SignupPolicy {
	c.signupPolicyOnce.Do(func() {
		c.signupPolicy = services.NewSignupPolicy(c.cfg.SignupMode, c.UserRepo(), c.GroupRepo())
		c.signupPolicy.SetInviteGuessGuard(c.InviteGuessGuard())
	})
	return c.signupPolicy
}

// InviteGuessGuard returns the budgets that hold back guessing of spoken
// invite codes (INVITE_CODE_GUESSES_PER_IP_HOUR, INVITE_CODE_GUESSES_PER_HOUR).
// One guard, shared by every place a code is read.
func (c *Container) InviteGuessGuard() *services.InviteGuessGuard {
	c.inviteGuessGuardOnce.Do(func() {
		c.inviteGuessGuard = services.NewInviteGuessGuard(c.AuthRepo(), c.cfg.InviteCodeGuessesPerIPHour, c.cfg.InviteCodeGuessesPerHour)
	})
	return c.inviteGuessGuard
}

// HandoverService returns what lets someone go on as themselves on another
// device. Its guesses have budgets of their own: the per-address one of spoken
// invites, and ten times their server-wide one, as its codes are eight
// characters long.
func (c *Container) HandoverService() *services.HandoverService {
	guesses := services.NewInviteGuessGuard(c.AuthRepo(), c.cfg.InviteCodeGuessesPerIPHour, 10*c.cfg.InviteCodeGuessesPerHour).Of("handover-guess")
	return services.NewHandoverService(c.AuthRepo(), c.JWT(), guesses, c.cfg.SecretKey)
}

// MemberClaimService returns the singleton "That was me" service (plans/071).
func (c *Container) MemberClaimService() *services.MemberClaimService {
	c.memberClaimOnce.Do(func() {
		c.memberClaim = services.NewMemberClaimService(repositories.NewMemberClaimRepository(c.DB()), c.FinanceRepo(), c.GroupRepo())
		c.memberClaim.SetHub(c.SSEHub())
		c.memberClaim.SetDispatcher(c.NotificationService())
	})
	return c.memberClaim
}

// GroupService returns the singleton group service.
func (c *Container) GroupService() *services.GroupService {
	c.groupServiceOnce.Do(func() {
		c.groupService = services.NewGroupService(c.GroupRepo(), c.UserRepo())
		c.groupService.SetHub(c.SSEHub())
		c.groupService.SetFiles(c.AttachmentService())
		c.groupService.SetInviteGuessGuard(c.InviteGuessGuard())
		// "Moved out" tells the person asked about (D-82).
		c.groupService.SetDispatcher(c.NotificationService())
		// Only gate household growth when billing is actually configured; a
		// self-hosted instance without it keeps unlimited households.
		if c.BillingService().Enabled() {
			c.groupService.SetMemberGate(c.BillingService())
		}
	})
	return c.groupService
}

// BillingRepo returns the singleton billing repository.
func (c *Container) BillingRepo() *repositories.BillingRepository {
	c.billingRepoOnce.Do(func() {
		c.billingRepo = repositories.NewBillingRepository(c.db)
	})
	return c.billingRepo
}

// PolarClient returns the singleton Polar API client. It is created in a
// disabled state when POLAR_ACCESS_TOKEN is unset and makes no outbound calls.
func (c *Container) PolarClient() *polarsvc.Client {
	c.polarClientOnce.Do(func() {
		c.polarClient = polarsvc.New(c.cfg.PolarBaseURL, c.cfg.PolarAccessToken)
	})
	return c.polarClient
}

// AppleIAPClient returns the singleton Apple App Store verification client. It
// is disabled (verifies nothing) when Apple IAP credentials are unset.
func (c *Container) AppleIAPClient() *appstoresvc.Client {
	c.appleIAPClientOnce.Do(func() {
		c.appleIAPClient = appstoresvc.New(appstoresvc.Config{
			BundleID:           c.cfg.AppleIAPBundleID,
			Environment:        c.cfg.AppleIAPEnvironment,
			AppAppleID:         int64(c.cfg.AppleIAPAppID),
			ProductIDMonthly:   c.cfg.AppleIAPProductMonthly,
			ProductIDYearly:    c.cfg.AppleIAPProductYearly,
			ProductIDSupporter: c.cfg.AppleIAPProductSupporter,
		})
	})
	return c.appleIAPClient
}

// GoogleIAPClient returns the singleton Google Play verification client. It is
// disabled when the service account or package name is unset.
func (c *Container) GoogleIAPClient() *playstoresvc.Client {
	c.googleIAPClientOnce.Do(func() {
		c.googleIAPClient = playstoresvc.New(playstoresvc.Config{
			PackageName:        c.cfg.GooglePlayPackageName,
			ServiceAccountJSON: c.cfg.GooglePlayServiceAccountJSON,
			SubscriptionID:     c.cfg.GooglePlaySubscriptionID,
			BasePlanMonthly:    c.cfg.GooglePlayProductMonthly,
			BasePlanYearly:     c.cfg.GooglePlayProductYearly,
		})
	})
	return c.googleIAPClient
}

// BillingService returns the singleton premium entitlement service.
func (c *Container) BillingService() *services.BillingService {
	c.billingServiceOnce.Do(func() {
		c.billingService = services.NewBillingService(
			c.BillingRepo(),
			c.GroupRepo(),
			c.UserRepo(),
			c.PolarClient(),
			c.AppleIAPClient(),
			c.GoogleIAPClient(),
			services.BillingConfig{
				FreeMemberLimit:      c.cfg.FreeMemberLimit,
				ProductIDMonthly:     c.cfg.PolarProductIDMonthly,
				ProductIDYearly:      c.cfg.PolarProductIDYearly,
				DefaultDiscountID:    c.cfg.PolarDefaultDiscountID,
				CheckoutSuccessURL:   c.cfg.CheckoutSuccessURL,
				AppleProductMonthly:  c.cfg.AppleIAPProductMonthly,
				AppleProductYearly:   c.cfg.AppleIAPProductYearly,
				GoogleProductMonthly: c.cfg.GooglePlayProductMonthly,
				GoogleProductYearly:  c.cfg.GooglePlayProductYearly,

				ProductIDSupporter:     c.cfg.PolarProductIDSupporter,
				AppleProductSupporter:  c.cfg.AppleIAPProductSupporter,
				GoogleProductSupporter: c.cfg.GooglePlayProductSupporter,
			},
		)
	})
	return c.billingService
}

// GoogleClient returns the singleton Google OAuth client.
func (c *Container) GoogleClient() *oauthclient.GoogleClient {
	c.googleClientOnce.Do(func() {
		c.googleClient = oauthclient.NewGoogleClient(c.cfg)
	})
	return c.googleClient
}

// AppleClient returns the singleton Apple OAuth client.
func (c *Container) AppleClient() *oauthclient.AppleClient {
	c.appleClientOnce.Do(func() {
		c.appleClient = oauthclient.NewAppleClient(c.cfg)
	})
	return c.appleClient
}

// GuestService returns the singleton guest service.
func (c *Container) GuestService() *services.GuestService {
	c.guestServiceOnce.Do(func() {
		c.guestService = services.NewGuestServiceWithAuth(c.UserRepo(), c.JWT(), c.Password(), c.AuthRepo())
		c.guestService.SetLetters(c.Letters())
		c.guestService.SetHub(c.SSEHub())
		c.guestService.SetEmailConfigured(c.cfg.EmailConfigured())
		c.guestService.SetLimits(services.GuestLimits{
			PerIPHour:            c.cfg.GuestCreateIPHourlyLimit,
			PerDeviceDay:         c.cfg.GuestCreateDeviceDailyLimit,
			PerIPHourWithInstall: c.cfg.GuestCreateIPHourlyLimitWithInstall,
		})
	})
	return c.guestService
}

// OAuthService returns the singleton OAuth service.
func (c *Container) OAuthService() *services.OAuthService {
	c.oauthServiceOnce.Do(func() {
		c.oauthService = services.NewOAuthService(c.UserRepo(), c.AuthRepo(), c.JWT(), c.GoogleClient(), c.AppleClient())
		c.oauthService.SetSignupPolicy(c.SignupPolicy())
		c.oauthService.SetHub(c.SSEHub())
	})
	return c.oauthService
}

func (c *Container) IntegrationCredentialService() *services.IntegrationCredentialService {
	c.integrationCredentialServiceOnce.Do(func() {
		c.integrationCredentialService = services.NewIntegrationCredentialService(c.IntegrationCredentialRepo(), c.GroupRepo())
	})
	return c.integrationCredentialService
}

// ListService returns the singleton list service.
func (c *Container) ListService() *services.ListService {
	c.listServiceOnce.Do(func() {
		c.listService = services.NewListService(c.ListRepo(), c.GroupRepo())
		c.listService.SetHub(c.SSEHub())
		c.listService.SetPush(c.Push())
		c.listService.SetDispatcher(c.NotificationService())
		c.listService.SetAttachments(c.AttachmentService())
		c.listService.SetExpenses(c.FinanceService())
	})
	return c.listService
}

// TemplateService returns the singleton template service.
func (c *Container) TemplateService() *services.TemplateService {
	c.templateServiceOnce.Do(func() {
		c.templateService = services.NewTemplateService(c.TemplateRepo(), c.GroupRepo())
	})
	return c.templateService
}

// ChoreService returns the singleton chore service.
func (c *Container) ChoreService() *services.ChoreService {
	c.choreServiceOnce.Do(func() {
		c.choreService = services.NewChoreService(c.ChoreRepo(), c.GroupRepo(), c.ListRepo())
		c.choreService.SetHub(c.SSEHub())
		c.choreService.SetCanonicalNameResolver(c.GroceryService().ResolveIngredientName)
	})
	return c.choreService
}

// FinanceService returns the singleton finance service.
func (c *Container) FinanceService() *services.FinanceService {
	c.financeServiceOnce.Do(func() {
		c.financeService = services.NewFinanceService(c.FinanceRepo(), c.GroupRepo())
		c.financeService.SetDispatcher(c.NotificationService())
		c.financeService.SetHub(c.SSEHub())
		c.financeService.SetAttachments(c.AttachmentService())
		c.financeService.SetUsers(c.UserRepo())
	})
	return c.financeService
}

// RecipeService returns the singleton recipe service.
func (c *Container) RecipeService() *services.RecipeService {
	c.recipeServiceOnce.Do(func() {
		c.recipeService = services.NewRecipeService(c.RecipeRepo(), c.GroupRepo(), c.UserRepo())
		c.recipeService.SetHub(c.SSEHub())
	})
	return c.recipeService
}

// RecipeCookService returns the household's cooked history (plans/064).
// Built for its one caller, the recipe handler.
func (c *Container) RecipeCookService() *services.RecipeCookService {
	return services.NewRecipeCookService(repositories.NewRecipeCookRepo(c.db), c.RecipeService(), c.GroupRepo(), c.MealPlanRepo())
}

// MealPlanService returns the singleton meal plan service.
func (c *Container) MealPlanService() *services.MealPlanService {
	c.mealPlanServiceOnce.Do(func() {
		c.mealPlanService = services.NewMealPlanService(c.MealPlanRepo(), c.GroupRepo(), c.RecipeRepo(), c.ListRepo())
		c.mealPlanService.SetHub(c.SSEHub())
		c.mealPlanService.SetCanonicalNameResolver(c.GroceryService().ResolveIngredientName)
		c.mealPlanService.SetDispatcher(c.NotificationService())
	})
	return c.mealPlanService
}

// CalendarService returns the singleton calendar service.
func (c *Container) CalendarService() *services.CalendarService {
	c.calendarServiceOnce.Do(func() {
		c.calendarService = services.NewCalendarService(c.MealPlanRepo(), c.RecipeRepo(), c.ChoreRepo(), c.FinanceRepo(), c.GroupRepo(), c.PinwallRepo(), c.ListRepo())
		c.calendarService.SetExternalEvents(c.ExternalCalendarService())
	})
	return c.calendarService
}

// ExternalCalendarService returns the singleton service behind members'
// synced calendars. The ICS URL key derives from SECRET_KEY.
func (c *Container) ExternalCalendarService() *services.ExternalCalendarService {
	c.externalCalendarServiceOnce.Do(func() {
		svc, err := services.NewExternalCalendarService(
			repositories.NewExternalCalendarRepository(c.db), c.GroupRepo(), c.cfg.SecretKey,
		)
		if err != nil {
			// Only fails if AES or HKDF are unavailable: nothing to run without.
			panic("external calendar service: " + err.Error())
		}
		svc.SetHub(c.SSEHub())
		svc.SetLogger(c.logger)
		c.externalCalendarService = svc
	})
	return c.externalCalendarService
}

// NotificationService returns the singleton notification service.
// Mail is injected so the email channel is active; email delivery is still
// opt-in per user (EmailEnabled defaults false).
func (c *Container) NotificationService() *services.NotificationService {
	c.notificationServiceOnce.Do(func() {
		c.notificationService = services.NewNotificationServiceWithMail(
			c.NotificationRepo(), c.ActivityRepo(), c.GroupRepo(), c.Push(), c.Mail(),
		)
		c.notificationService.SetHub(c.SSEHub())
		c.notificationService.SetLogger(c.logger)
		c.notificationService.SetWebApp(c.cfg.FrontendURL)
	})
	return c.notificationService
}

// ActivityService returns the singleton activity log service.
func (c *Container) ActivityService() *services.ActivityService {
	c.activityServiceOnce.Do(func() {
		c.activityService = services.NewActivityService(c.ActivityRepo(), c.GroupRepo())
	})
	return c.activityService
}

// HomeService returns the service that composes the initial household view.
func (c *Container) HomeService() *services.HomeService {
	c.homeServiceOnce.Do(func() {
		c.homeService = services.NewHomeService(
			c.GroupService(),
			c.ActivityService(),
			c.PinwallService(),
			c.MealPlanService(),
			c.RecipeService(),
		)
	})
	return c.homeService
}

// WidgetService returns the service behind the home screen widget snapshot.
func (c *Container) WidgetService() *services.WidgetService {
	c.widgetServiceOnce.Do(func() {
		c.widgetService = services.NewWidgetService(c.GroupService(), c.ListService(), c.ChoreService()).
			WithHouseholdToday(c.MealPlanService(), c.RecipeRepo(), c.FinanceService())
	})
	return c.widgetService
}

// ProductEventService returns the singleton product event service
// (plans/048 stage 8).
func (c *Container) ProductEventService() *services.ProductEventService {
	c.productEventServiceOnce.Do(func() {
		c.productEventService = services.NewProductEventService(
			repositories.NewProductEventRepository(c.db),
			c.GroupRepo(),
		)
	})
	return c.productEventService
}

// WidgetDeviceRepo returns the singleton widget device repository.
func (c *Container) WidgetDeviceRepo() *repositories.WidgetDeviceRepository {
	c.widgetDeviceRepoOnce.Do(func() {
		c.widgetDeviceRepo = repositories.NewWidgetDeviceRepository(c.db)
	})
	return c.widgetDeviceRepo
}

// WidgetRefreshNotifier returns the singleton widget refresh notifier. It
// sends WidgetKit pushes too, through the push relay when PUSH_RELAY_URL is
// set, else when APNs token auth is configured.
func (c *Container) WidgetRefreshNotifier() *services.WidgetRefreshNotifier {
	c.widgetRefreshOnce.Do(func() {
		var widgetKit interface {
			SendWidgetPush(ctx context.Context, deviceToken string) error
		}
		if c.cfg.PushRelayURL != "" {
			if relay := c.PushRelay(); relay != nil {
				widgetKit = relay
			}
		} else {
			client, err := pushservice.NewAPNSClient(c.cfg.APNSKeyP8, c.cfg.APNSKeyID, c.cfg.APNSTeamID, c.cfg.APNSBundleID, c.cfg.APNSSandbox)
			if err != nil {
				c.logger.Warn().Err(err).Msg("APNs is misconfigured; WidgetKit push is off")
				watch.Here().Broken(watch.PushAPNs, err)
			} else if client != nil {
				client.Watch()
				widgetKit = client
			}
		}
		c.widgetRefresh = services.NewWidgetRefreshNotifier(c.GroupRepo(), c.WidgetDeviceRepo(), c.Push(), widgetKit, c.logger)
	})
	return c.widgetRefresh
}

// WeeklySummaryService returns the singleton weekly summary service.
func (c *Container) WeeklySummaryService() *services.WeeklySummaryService {
	c.weeklySummaryServiceOnce.Do(func() {
		c.weeklySummaryService = services.NewWeeklySummaryService(c.WeeklySummaryRepo(), c.GroupRepo())
	})
	return c.weeklySummaryService
}

// PinwallService returns the singleton pinwall service.
func (c *Container) PinwallService() *services.PinwallService {
	c.pinwallServiceOnce.Do(func() {
		c.pinwallService = services.NewPinwallService(c.PinwallRepo(), c.GroupRepo())
		c.pinwallService.SetHub(c.SSEHub())
		c.pinwallService.SetMedia(c.PinwallMediaService())
		c.pinwallService.SetAttachments(c.AttachmentService())
	})
	return c.pinwallService
}

// AttachmentService returns the singleton attachment service.
func (c *Container) AttachmentService() *services.AttachmentService {
	c.attachmentServiceOnce.Do(func() {
		c.attachmentService = services.NewAttachmentService(c.cfg, c.AttachmentRepo(), c.GroupRepo(), c.Storage())
		c.attachmentService.SetHub(c.SSEHub())
	})
	return c.attachmentService
}

func (c *Container) ExpenseReceiptService() *services.ExpenseReceiptService {
	c.expenseReceiptServiceOnce.Do(func() {
		c.expenseReceiptService = services.NewExpenseReceiptService(
			c.FinanceRepo(),
			c.GroupRepo(),
			c.AttachmentRepo(),
			c.ExpenseAttachmentRepo(),
			c.Storage(),
		)
	})
	return c.expenseReceiptService
}

func (c *Container) PinwallMediaService() *services.PinwallMediaService {
	c.pinwallMediaServiceOnce.Do(func() {
		c.pinwallMediaService = services.NewPinwallMediaService(
			c.PinwallRepo(),
			c.GroupRepo(),
			c.AttachmentRepo(),
			c.PinwallAttachmentRepo(),
			c.Storage(),
		)
		c.pinwallMediaService.SetHub(c.SSEHub())
	})
	return c.pinwallMediaService
}

func (c *Container) ListItemPhotoService() *services.ListItemPhotoService {
	c.listItemPhotoServiceOnce.Do(func() {
		c.listItemPhotoService = services.NewListItemPhotoService(
			c.ListRepo(),
			c.GroupRepo(),
			c.AttachmentRepo(),
			c.ListItemAttachmentRepo(),
			c.Storage(),
		)
	})
	return c.listItemPhotoService
}

// ShareService returns the singleton share target service.
func (c *Container) ShareService() *services.ShareService {
	c.shareServiceOnce.Do(func() {
		c.shareService = services.NewShareService(c.ListRepo(), c.RecipeRepo(), c.GroupRepo())
		c.shareService.SetHub(c.SSEHub())
	})
	return c.shareService
}

// SSEHub returns the singleton SSE hub for real-time broadcasts.
func (c *Container) SSEHub() *sse.Hub {
	c.sseHubOnce.Do(func() {
		c.sseHub = sse.New()
		// Keep unit-test and embedded containers (which often have no pool)
		// local-only, while production instances get durable replay and
		// PostgreSQL LISTEN/NOTIFY fan-out automatically.
		if c.db != nil {
			c.sseHub.SetDescriber(services.DescribeLists(c.ListRepo()))
			c.sseHub.SetStore(sse.NewPostgresStore(c.Pool(), ""))
		}
	})
	return c.sseHub
}

// GroceryRepo returns the singleton grocery repository.
func (c *Container) GroceryRepo() *repositories.GroceryRepository {
	c.groceryRepoOnce.Do(func() {
		c.groceryRepo = repositories.NewGroceryRepository(c.db)
	})
	return c.groceryRepo
}

// GroceryService returns the singleton grocery service.
func (c *Container) GroceryService() *services.GroceryService {
	c.groceryServiceOnce.Do(func() {
		c.groceryService = services.NewGroceryService(c.GroceryRepo(), c.GroupRepo())
		c.groceryService.SetHub(c.SSEHub())
	})
	return c.groceryService
}

// FxService returns the singleton FX-rate advisory service.
// The feature is opt-in: when FX_RATE_API_URL is empty the service is created
// in "disabled" mode and no outbound calls are ever made. When it is set, the
// feed is checked at startup and now and then (WatchServices).
func (c *Container) FxService() *fxsvc.RateService {
	c.fxServiceOnce.Do(func() {
		enabled := c.cfg.FxRateAPIURL != ""
		var provider fxsvc.Provider
		if enabled {
			provider = fxsvc.NewFrankfurterProvider(c.cfg.FxRateAPIURL, c.cfg.FxRateAPIKey)
		}
		c.fxService = fxsvc.NewRateService(provider, enabled)
	})
	return c.fxService
}
