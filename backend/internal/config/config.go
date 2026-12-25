package config

import (
	"crypto/ed25519"
	"encoding/base64"
	"fmt"
	"net"
	"net/url"
	"os"
	"reflect"
	"slices"
	"strconv"
	"strings"

	"github.com/joho/godotenv"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/services/polar"
)

// Config holds all application configuration loaded from environment variables.
// Values are populated from a .env file (if present) and the process environment.
type Config struct {
	// Required
	DatabaseURL      string `env:"DATABASE_URL" required:"true" secret:"true"`
	SecretKey        string `env:"SECRET_KEY" required:"true" secret:"true"`
	SessionSecretKey string `env:"SESSION_SECRET_KEY" required:"true" secret:"true"`

	// Application
	Environment              string `env:"ENVIRONMENT" default:"development"`
	FrontendURL              string `env:"FRONTEND_URL" default:"http://localhost:5173"`
	Port                     string `env:"PORT" default:"8000"`
	APIPrefix                string `env:"API_PREFIX" default:"/api"`
	AccessTokenExpireMinutes int    `env:"ACCESS_TOKEN_EXPIRE_MINUTES" default:"15"`
	TokenIssuer              string `env:"TOKEN_ISSUER" default:"mitlist"`
	TokenAudience            string `env:"TOKEN_AUDIENCE" default:"mitlist-api"`
	RunMigrationsOnStartup   bool   `env:"RUN_MIGRATIONS_ON_STARTUP" default:"true"`
	LogLevel                 string `env:"LOG_LEVEL"`

	// OAuth — Google
	GoogleClientID     string `env:"GOOGLE_CLIENT_ID"`
	GoogleClientSecret string `env:"GOOGLE_CLIENT_SECRET" secret:"true"`
	GoogleRedirectURI  string `env:"GOOGLE_REDIRECT_URI"`

	// OAuth — Apple
	AppleClientID    string `env:"APPLE_CLIENT_ID"`
	AppleTeamID      string `env:"APPLE_TEAM_ID"`
	AppleKeyID       string `env:"APPLE_KEY_ID"`
	ApplePrivateKey  string `env:"APPLE_PRIVATE_KEY" secret:"true"`
	AppleRedirectURI string `env:"APPLE_REDIRECT_URI" default:"https://mitlistbe.mohamad.dev/api/v1/auth/apple/callback"`

	// OAuth — Allowlist
	OAuthRedirectAllowlist string `env:"OAUTH_REDIRECT_ALLOWLIST"`

	// Email + password sign-in. The hosted service signs people in with
	// Google or Apple only; a self-hosted instance usually has neither, so
	// this is the door it needs. Off by default because turning it on
	// exposes register, login, password reset and change-password on the
	// public API. Clients read the flag from GET /oauth/providers.
	PasswordAuthEnabled bool `env:"PASSWORD_AUTH_ENABLED" default:"false"`

	// Guest accounts: a one-tap "continue without signing up" session. Off by
	// default because an unauthenticated POST that mints working accounts is
	// the easiest thing on the API to abuse, and the hosted service no longer
	// offers it. Existing guests keep refreshing and upgrading either way;
	// only the creation of new ones is gated. Clients read the flag from
	// GET /oauth/providers and hide the door when it is off.
	GuestAuthEnabled bool `env:"GUEST_AUTH_ENABLED" default:"false"`
	// GuestStartEnabled lets a signed-out device start as a guest without an
	// invite (D-79: the app opens straight into a household, the account
	// comes later). On by default, but only where guest accounts are on
	// (GuestStartOn) and SIGNUP_MODE is open; off, a new guest needs a
	// household invite code that still works.
	GuestStartEnabled bool `env:"GUEST_START_ENABLED" default:"true"`
	// New guests one IP address may create an hour, and one install (the
	// app's X-Mitlist-Install-ID) a day, on top of the fixed 30 a day per IP
	// (150 for requests that carry an install id) and 3 a month per attested
	// install. 0 leaves that budget out.
	GuestCreateIPHourlyLimit    int `env:"GUEST_CREATE_IP_HOURLY_LIMIT" default:"10"`
	GuestCreateDeviceDailyLimit int `env:"GUEST_CREATE_DEVICE_DAILY_LIMIT" default:"5"`
	// GuestCreateIPHourlyLimitWithInstall is an address's hourly limit for
	// requests the per-install budget holds (phones behind one carrier
	// address); 0 turns it off. The address's daily ceiling stays.
	GuestCreateIPHourlyLimitWithInstall int `env:"GUEST_CREATE_IP_HOURLY_LIMIT_WITH_INSTALL" default:"50"`
	// AbandonedHouseholdCleanup: what the nightly cleanup of households only
	// retired guests ever lived in does: "dry_run" (default) logs them,
	// "delete" deletes them, "off" does nothing.
	AbandonedHouseholdCleanup string `env:"ABANDONED_HOUSEHOLD_CLEANUP" default:"dry_run"`
	// Spoken invite codes are 4 characters, so guessing them is held back:
	// spoken codes that match nothing, per IP address an hour and across the
	// whole server an hour. Past either, spoken codes are refused (429) until
	// the hour is over; long codes and links keep working. 0 leaves that
	// budget out.
	InviteCodeGuessesPerIPHour int `env:"INVITE_CODE_GUESSES_PER_IP_HOUR" default:"10"`
	InviteCodeGuessesPerHour   int `env:"INVITE_CODE_GUESSES_PER_HOUR" default:"120"`
	// SignupMode is who may create a new account: "open" (anyone, the
	// default), "invite" (the first account, then only with a household
	// invite code that still works) or "closed" (the first account only).
	SignupMode string `env:"SIGNUP_MODE" default:"open"`

	// Web Push
	VapidPrivateKey string `env:"VAPID_PRIVATE_KEY" secret:"true"`
	VapidPublicKey  string `env:"VAPID_PUBLIC_KEY"`
	VapidSubject    string `env:"VAPID_SUBJECT" default:"mailto:noreply@mitlist.me"`

	// Firebase / FCM (mobile push)
	// Set FIREBASE_PROJECT_ID and FIREBASE_SERVICE_ACCOUNT_JSON (raw JSON string)
	// to enable FCM push to Android and iOS devices.
	FirebaseProjectID string `env:"FIREBASE_PROJECT_ID"`
	// App Check JWTs use the numeric Firebase project number for issuer and
	// audience validation. It is separate from FirebaseProjectID, which is
	// sufficient for FCM but not for verifying App Check tokens.
	FirebaseProjectNumber         string `env:"FIREBASE_PROJECT_NUMBER"`
	FirebaseAppCheckRequired      bool   `env:"FIREBASE_APP_CHECK_REQUIRED" default:"false"`
	FirebaseAppCheckAllowedAppIDs string `env:"FIREBASE_APP_CHECK_ALLOWED_APP_IDS"`
	FirebaseServiceAccount        string `env:"FIREBASE_SERVICE_ACCOUNT_JSON" secret:"true"`

	// APNs token auth, for iOS 26 WidgetKit pushes to home screen widgets
	// (FCM cannot send that push type). All three of key, key id and team
	// id turn it on; without them widgets still refresh through FCM.
	// APNS_KEY_P8 is the contents of the AuthKey_<id>.p8 file.
	APNSKeyP8    string `env:"APNS_KEY_P8" secret:"true"`
	APNSKeyID    string `env:"APNS_KEY_ID"`
	APNSTeamID   string `env:"APNS_TEAM_ID"`
	APNSBundleID string `env:"APNS_BUNDLE_ID" default:"me.mitlist"`
	APNSSandbox  bool   `env:"APNS_SANDBOX" default:"false"`

	// PushRelayURL sends mobile pushes through the project's push relay
	// (plans/056 2c), so the store builds of the app get them from a self-host.
	// Off when empty. Set, it is used instead of FIREBASE_* and APNS_* for
	// phones and widgets; the instance key is derived from SECRET_KEY.
	PushRelayURL string `env:"PUSH_RELAY_URL"`

	// Cloudflare Turnstile guards guest creation from the web, where App
	// Check's attestation providers (Play Integrity, App Attest) do not apply.
	// Web builds no longer ship an App Check provider at all; mobile still does,
	// so the two run side by side rather than one replacing the other.
	TurnstileSecretKey string `env:"TURNSTILE_SECRET_KEY" secret:"true"`

	// Email. Setting AWS_SES_REGION opts into Amazon SES as the primary
	// provider. Otherwise mail goes out over SMTP: the generic SMTP_* server
	// below when SMTP_HOST is set (any provider or your own relay), then the
	// SendGrid and Brevo relays the hosted service uses. With none of them
	// configured the server runs without email, and password sign-up skips
	// address verification (see EmailConfigured).
	//
	// SES gets its own credential pair rather than sharing the AWS_* keys
	// under "File Storage": those point at whatever S3-compatible provider is
	// configured, which on the hosted service is Cloudflare R2, and R2 keys
	// mean nothing to SES. Leave the pair empty to use the ambient AWS
	// credential chain (an instance or task role).
	SESRegion           string `env:"AWS_SES_REGION"`
	SESConfigurationSet string `env:"AWS_SES_CONFIGURATION_SET"`
	SESAccessKeyID      string `env:"AWS_SES_ACCESS_KEY_ID"`
	SESSecretAccessKey  string `env:"AWS_SES_SECRET_ACCESS_KEY" secret:"true"`

	// Generic SMTP server, tried before SendGrid and Brevo. SMTP_TLS picks
	// how the connection is protected: "starttls" (the default; submission
	// on 587 upgraded with STARTTLS, which the server must offer), "tls"
	// (implicit TLS from the first byte, usually port 465), or "none" (a
	// plaintext trusted relay; credentials are then only sent to localhost).
	SMTPHost     string `env:"SMTP_HOST"`
	SMTPPort     int    `env:"SMTP_PORT" default:"587"`
	SMTPUsername string `env:"SMTP_USERNAME"`
	SMTPPassword string `env:"SMTP_PASSWORD" secret:"true"`
	SMTPTLS      string `env:"SMTP_TLS" default:"starttls"`

	// SendGrid and Brevo SMTP relays (the hosted service's providers).
	SendGridSMTPHost string `env:"SENDGRID_SMTP_HOST" default:"smtp.sendgrid.net"`
	SendGridSMTPPort int    `env:"SENDGRID_SMTP_PORT" default:"587"`
	SendGridSMTPUser string `env:"SENDGRID_SMTP_USER"`
	SendGridSMTPPass string `env:"SENDGRID_SMTP_PASS" secret:"true"`
	BrevoSMTPHost    string `env:"BREVO_SMTP_HOST" default:"smtp-relay.sendinblue.com"`
	BrevoSMTPPort    int    `env:"BREVO_SMTP_PORT" default:"587"`
	BrevoSMTPUser    string `env:"BREVO_SMTP_USER"`
	BrevoSMTPPass    string `env:"BREVO_SMTP_PASS" secret:"true"`
	MailFromEmail    string `env:"MAIL_FROM_EMAIL" default:"noreply@mitlist.me"`
	// MailFromName is the display name in front of MailFromEmail, so the
	// inbox shows "mitlist" rather than a bare noreply address.
	MailFromName string `env:"MAIL_FROM_NAME" default:"mitlist"`

	// Onboarding tips: a short email series after sign-up. Off unless the
	// API knows its own public origin, because every message must carry a
	// working unsubscribe link and that link points at this API.
	OnboardingEmailsEnabled bool   `env:"ONBOARDING_EMAILS_ENABLED" default:"true"`
	PublicAPIURL            string `env:"PUBLIC_API_URL"`
	// Re-engagement check-in: one feedback request to accounts that have not
	// opened the app for a week. Same opt-out and PUBLIC_API_URL requirement
	// as the tips.
	ReengagementEmailsEnabled bool `env:"REENGAGEMENT_EMAILS_ENABLED" default:"true"`

	// Sentry / GlitchTip error tracking
	SentryDSN string `env:"SENTRY_DSN" secret:"true"`
	// GlitchTipDSN is read when SENTRY_DSN is empty, so one name
	// (GLITCHTIP_DSN) works for the server and the app builds alike.
	GlitchTipDSN           string  `env:"GLITCHTIP_DSN" secret:"true"`
	SentryRelease          string  `env:"SENTRY_RELEASE"`
	SentryServerName       string  `env:"SENTRY_SERVER_NAME"`
	SentryTracesSampleRate float64 `env:"SENTRY_TRACES_SAMPLE_RATE" default:"0"`
	SentryDebug            bool    `env:"SENTRY_DEBUG" default:"false"`

	// File Storage
	AWSAccessKeyID     string `env:"AWS_ACCESS_KEY_ID"`
	AWSSecretAccessKey string `env:"AWS_SECRET_ACCESS_KEY" secret:"true"`
	AWSRegion          string `env:"AWS_REGION" default:"us-east-1"`
	S3BucketName       string `env:"S3_BUCKET_NAME"`
	S3EndpointURL      string `env:"S3_ENDPOINT_URL"`
	// StorageLocalPath stores files on local disk when S3_BUCKET_NAME is
	// empty, for a self-host without object storage. The API then serves
	// uploads and downloads itself through signed URLs on PUBLIC_API_URL,
	// which must be set. The production image defaults it to /app/data/uploads.
	StorageLocalPath string `env:"STORAGE_LOCAL_PATH"`

	// Self-host (internal/selfhost). All off unless set; the self-host
	// compose files set them. BackupPath is the folder backups go to: one a
	// day (BACKUP_DAILY), the newest BACKUP_KEEP kept, and one before an
	// update changes the database (BACKUP_BEFORE_UPDATE).
	BackupPath         string `env:"BACKUP_PATH"`
	BackupKeep         int    `env:"BACKUP_KEEP" default:"7"`
	BackupDaily        bool   `env:"BACKUP_DAILY" default:"true"`
	BackupBeforeUpdate bool   `env:"BACKUP_BEFORE_UPDATE" default:"true"`
	// ServerStatus opens the status page to the server's owner: the account
	// with SERVER_OWNER_EMAIL, else the server's first account.
	ServerStatus     bool   `env:"SERVER_STATUS" default:"false"`
	ServerOwnerEmail string `env:"SERVER_OWNER_EMAIL"`
	// UpdateCheck asks the image registry once a day which versions exist
	// (MITLIST_IMAGE names the image). The request carries nothing about the
	// server or its people.
	UpdateCheck bool   `env:"UPDATE_CHECK" default:"false"`
	Image       string `env:"MITLIST_IMAGE"`

	// The studio's back office (internal/people, docs/people-and-numbers.md).
	// All off unless set; a self-host leaves them empty and has none of it.
	//
	// StaffroomPublicKey opens the people routes to requests signed with its
	// private half: raw Ed25519 public keys in base64, comma-separated. Empty,
	// the routes do not exist. Needs PUBLIC_API_URL.
	StaffroomPublicKey string `env:"STAFFROOM_PUBLIC_KEY"`
	// StaffroomURL and StaffroomMetricsKey send yesterday's counts to
	// Staffroom once a day. Both or neither.
	StaffroomURL        string `env:"STAFFROOM_URL"`
	StaffroomMetricsKey string `env:"STAFFROOM_METRICS_KEY" secret:"true"`

	// Network
	TrustedProxies string `env:"TRUSTED_PROXIES" default:""`

	// Limits
	MaxActiveListsPerGroup int `env:"MAX_ACTIVE_LISTS_PER_GROUP" default:"100"`
	MaxItemsPerList        int `env:"MAX_ITEMS_PER_LIST" default:"1000"`
	// MaxFileSizeBytes caps one upload. Set by MAX_FILE_SIZE_BYTES or, when
	// that is unset, MAX_FILE_SIZE_MB (see Load); 10 MiB by default.
	MaxFileSizeBytes     int `env:"MAX_FILE_SIZE_BYTES" default:"10485760"`
	MaxStoragePerGroupGB int `env:"MAX_STORAGE_PER_GROUP_GB" default:"1"`

	// Feature Flags
	EnableVirusScanning   bool   `env:"ENABLE_VIRUS_SCANNING" default:"false"`
	VirusScannerEndpoint  string `env:"VIRUS_SCANNER_ENDPOINT"`
	EnableContentScanning bool   `env:"ENABLE_CONTENT_SCANNING" default:"true"`

	// FX Rate (opt-in). Set FX_RATE_API_URL to enable live exchange-rate suggestions.
	// Recommended value: https://api.frankfurter.dev/v1 (free, no key required).
	// Leave empty to keep the feature disabled (default — users enter rates manually).
	// If your provider requires authentication, set FX_RATE_API_KEY as well.
	FxRateAPIURL string `env:"FX_RATE_API_URL"`
	FxRateAPIKey string `env:"FX_RATE_API_KEY" secret:"true"`

	// Polar (household premium billing, opt-in). Leave POLAR_ACCESS_TOKEN empty
	// to keep billing disabled — households then grow without limit, which is
	// the correct behaviour for a self-hosted instance.
	PolarAccessToken      string `env:"POLAR_ACCESS_TOKEN" secret:"true"`
	PolarWebhookSecret    string `env:"POLAR_WEBHOOK_SECRET" secret:"true"`
	PolarProductIDMonthly string `env:"POLAR_PRODUCT_ID_MONTHLY"`
	PolarProductIDYearly  string `env:"POLAR_PRODUCT_ID_YEARLY"`
	// PolarProductIDSupporter is the one-time supporter pack. Leave empty to
	// not sell it; the app then unlocks its customisation for everyone.
	PolarProductIDSupporter string `env:"POLAR_PRODUCT_ID_SUPPORTER"`
	// PolarBaseURL points at the sandbox (https://sandbox-api.polar.sh) when
	// testing. Defaults to production.
	PolarBaseURL string `env:"POLAR_BASE_URL" default:"https://api.polar.sh"`
	// PolarDefaultDiscountID auto-applies a discount to every new checkout —
	// a launch promo, for instance. Customers can still enter their own code.
	PolarDefaultDiscountID string `env:"POLAR_DEFAULT_DISCOUNT_ID"`
	// CheckoutSuccessURL is where Polar returns the customer after paying.
	CheckoutSuccessURL string `env:"CHECKOUT_SUCCESS_URL" default:"https://app.mitlist.me/you"`

	// FreeMemberLimit is the largest household size that stays free. Only
	// enforced when billing is configured.
	FreeMemberLimit int `env:"FREE_MEMBER_LIMIT" default:"4"`

	// Apple In-App Purchase (opt-in, mobile only). Signed StoreKit transactions
	// and notifications are verified locally and only require the bundle id.
	// App Store Server API credentials are intentionally absent: this code does
	// not call that API, so accepting an unused private key would be misleading.
	AppleIAPBundleID    string `env:"APPLE_IAP_BUNDLE_ID"`
	AppleIAPEnvironment string `env:"APPLE_IAP_ENVIRONMENT" default:"Production"`
	// AppleIAPAppID is the numeric App Store Connect Apple ID. Apple includes it
	// in production notifications, where it is checked alongside the bundle id.
	AppleIAPAppID int `env:"APPLE_IAP_APP_ID"`
	// AppleIAPProductMonthly and AppleIAPProductYearly map an App Store product
	// id back to a billing interval, since StoreKit reports the product but not
	// the plan cadence in a form we key on.
	AppleIAPProductMonthly string `env:"APPLE_IAP_PRODUCT_MONTHLY"`
	AppleIAPProductYearly  string `env:"APPLE_IAP_PRODUCT_YEARLY"`
	// AppleIAPProductSupporter is the non-consumable supporter pack. Optional.
	AppleIAPProductSupporter string `env:"APPLE_IAP_PRODUCT_SUPPORTER"`

	// Google Play In-App Purchase (opt-in, mobile only). Leave
	// GOOGLE_PLAY_SERVICE_ACCOUNT_JSON empty to keep Google IAP disabled. The
	// service account verifies purchase tokens via the Play Developer API.
	GooglePlayPackageName        string `env:"GOOGLE_PLAY_PACKAGE_NAME"`
	GooglePlayServiceAccountJSON string `env:"GOOGLE_PLAY_SERVICE_ACCOUNT_JSON" secret:"true"`
	// GooglePubSubAudience and GooglePubSubServiceAccount secure the RTDN push
	// endpoint with Pub/Sub's Google-signed OIDC bearer token.
	GooglePubSubAudience       string `env:"GOOGLE_PUBSUB_AUDIENCE"`
	GooglePubSubServiceAccount string `env:"GOOGLE_PUBSUB_SERVICE_ACCOUNT"`
	// GooglePlaySubscriptionID is the Play Console subscription product id.
	GooglePlaySubscriptionID string `env:"GOOGLE_PLAY_SUBSCRIPTION_ID" default:"premium"`
	// GooglePlayProductMonthly and GooglePlayProductYearly are the base-plan ids
	// mapped to a billing interval, mirroring the Apple pair above.
	GooglePlayProductMonthly string `env:"GOOGLE_PLAY_PRODUCT_MONTHLY"`
	GooglePlayProductYearly  string `env:"GOOGLE_PLAY_PRODUCT_YEARLY"`
	// GooglePlayProductSupporter is the Play one-time product id of the
	// supporter pack. Optional.
	GooglePlayProductSupporter string `env:"GOOGLE_PLAY_PRODUCT_SUPPORTER"`
}

// Load reads the .env file (if it exists) and populates a Config from the environment.
// It applies defaults and validates that all required variables are present.
func Load() (*Config, error) {
	// Attempt to load .env file; ignore errors if it doesn't exist.
	_ = godotenv.Load()

	cfg := &Config{}
	v := reflect.ValueOf(cfg).Elem()
	t := v.Type()

	var missing []string

	for i := 0; i < t.NumField(); i++ {
		field := t.Field(i)
		envKey := field.Tag.Get("env")
		if envKey == "" {
			continue
		}

		raw := os.Getenv(envKey)
		if err := setField(v.Field(i), field.Tag, raw); err != nil {
			return nil, fmt.Errorf("failed to parse %s: %w", envKey, err)
		}

		if field.Tag.Get("required") == "true" && raw == "" && field.Tag.Get("default") == "" {
			missing = append(missing, envKey)
		}
	}

	if len(missing) > 0 {
		return nil, fmt.Errorf("missing required environment variables: %s", strings.Join(missing, ", "))
	}

	// The example env file offers MAX_FILE_SIZE_MB; MAX_FILE_SIZE_BYTES wins
	// when both are set.
	if mb := os.Getenv("MAX_FILE_SIZE_MB"); mb != "" && os.Getenv("MAX_FILE_SIZE_BYTES") == "" {
		n, err := strconv.Atoi(mb)
		if err != nil || n <= 0 {
			return nil, fmt.Errorf("failed to parse MAX_FILE_SIZE_MB: want a positive number of MiB, got %q", mb)
		}
		cfg.MaxFileSizeBytes = n << 20
	}

	if err := cfg.Validate(); err != nil {
		return nil, err
	}

	// Additional validations.
	if len(cfg.SecretKey) < 32 {
		return nil, fmt.Errorf("SECRET_KEY must be at least 32 characters")
	}
	if len(cfg.SessionSecretKey) < 32 {
		return nil, fmt.Errorf("SESSION_SECRET_KEY must be at least 32 characters")
	}

	return cfg, nil
}

// LogMasked logs the full configuration using zerolog with all secrets obscured.
func (c *Config) LogMasked() {
	masked := c.MaskSecrets()
	log.Info().Interface("config", masked).Msg("configuration loaded")
}

// LogIntegrationStatus logs which optional integrations are configured, so an
// operator can see at a glance what works on a fresh deployment. It never fails;
// unconfigured integrations are expected and merely reported.
func (c *Config) LogIntegrationStatus() {
	emailOn := c.EmailConfigured()
	webPushOn := c.VapidPublicKey != "" && c.VapidPrivateKey != ""
	pushRelayOn := c.PushRelayURL != ""
	mobilePushOn := pushRelayOn || (c.FirebaseProjectID != "" && c.FirebaseServiceAccount != "")
	appCheckOn := c.FirebaseAppCheckRequired
	// Local disk storage issues URLs on the API's own origin, so it only
	// works once PUBLIC_API_URL is known.
	localStorageOn := c.StorageLocalPath != "" && c.PublicAPIURL != ""
	storageOn := c.S3BucketName != "" || localStorageOn
	oauthOn := c.GoogleClientID != "" || c.AppleClientID != ""
	passwordOn := c.PasswordAuthEnabled
	guestOn := c.GuestAuthEnabled
	errorReportingOn := c.ErrorReportingDSN() != ""
	errorTracingOn := errorReportingOn && c.SentryTracesSampleRate > 0
	fxOn := c.FxRateAPIURL != ""
	billingOn := c.PolarAccessToken != ""

	log.Info().
		Bool("email", emailOn).
		Bool("web_push", webPushOn).
		Bool("mobile_push", mobilePushOn).
		Bool("push_relay", pushRelayOn).
		Bool("firebase_app_check", appCheckOn).
		Bool("file_storage", storageOn).
		Bool("oauth", oauthOn).
		Bool("password_auth", passwordOn).
		Bool("guest_auth", guestOn).
		Bool("guest_start", c.GuestStartOn()).
		Bool("error_reporting", errorReportingOn).
		Bool("error_tracing", errorTracingOn).
		Bool("fx_rates", fxOn).
		Bool("billing", billingOn).
		Msg("integration status")

	var disabled []string
	if !emailOn {
		disabled = append(disabled, "email (set SMTP_HOST and SMTP_USERNAME/SMTP_PASSWORD for your mail server, or AWS_SES_REGION, or SENDGRID_SMTP_USER/PASS, or BREVO_SMTP_USER/PASS)")
	}
	if !webPushOn {
		disabled = append(disabled, "web_push (set VAPID_PUBLIC_KEY and VAPID_PRIVATE_KEY)")
	}
	if !mobilePushOn {
		disabled = append(disabled, "mobile_push (on a self-host, set PUSH_RELAY_URL to reach the store apps through the push relay; for your own app build, FIREBASE_PROJECT_ID and FIREBASE_SERVICE_ACCOUNT_JSON)")
	}
	if !storageOn {
		if c.StorageLocalPath != "" {
			disabled = append(disabled, "file_storage (STORAGE_LOCAL_PATH is set but PUBLIC_API_URL is empty; set PUBLIC_API_URL to the API's public origin)")
		} else {
			disabled = append(disabled, "file_storage (set S3_BUCKET_NAME and AWS_* credentials, or on a self-host STORAGE_LOCAL_PATH plus PUBLIC_API_URL to keep files on local disk)")
		}
	}
	if !passwordOn {
		disabled = append(disabled, "password_auth (set PASSWORD_AUTH_ENABLED=true for email + password sign-in)")
	}
	if !billingOn {
		disabled = append(disabled, "billing (set POLAR_ACCESS_TOKEN and POLAR_WEBHOOK_SECRET; households grow without limit until then)")
	}
	if !c.AppleIAPEnabled() {
		disabled = append(disabled, "apple_iap (set APPLE_IAP_BUNDLE_ID and both APPLE_IAP_PRODUCT_* ids for App Store subscriptions)")
	}
	if !c.GoogleIAPEnabled() {
		disabled = append(disabled, "google_iap (set GOOGLE_PLAY_SERVICE_ACCOUNT_JSON and GOOGLE_PLAY_PACKAGE_NAME for Play Store subscriptions)")
	}
	if len(disabled) > 0 {
		log.Warn().Strs("disabled_integrations", disabled).
			Msg("some optional integrations are disabled; features depending on them will not work")
	}
	if guestOn && c.TurnstileSecretKey != "" && !appCheckOn {
		log.Warn().Msg("phones cannot start as guests: TURNSTILE_SECRET_KEY asks every new guest for a browser's proof, which a phone cannot give, and FIREBASE_APP_CHECK_REQUIRED, which takes the phone's own, is off")
	}
	// Errors, so they are reported and not only written down: someone meant to
	// turn this on, and nothing else would tell them that it is off.
	for _, name := range misnamedSettings(os.Environ()) {
		log.Error().Str("setting", name[0]).Str("read_as", name[1]).
			Msg("a setting is set under a name nothing reads")
	}
	for _, half := range c.halfSet() {
		log.Error().Str("off", half.what).Strs("missing", half.missing).
			Msg("settings that only work together are half set; what they turn on is off")
	}
	if passwordOn && !emailOn {
		log.Warn().Msg("email verification and password reset are disabled because no email provider is configured: new password accounts are signed in straight away without proving their address, and a forgotten password cannot be reset from the app. Set SMTP_HOST (or another email provider) to turn them on")
	}
	if !oauthOn && !passwordOn {
		if guestOn {
			log.Warn().Msg("no sign-in method is configured: only guest accounts can be created, and nobody can sign back in on another device. Set PASSWORD_AUTH_ENABLED=true or configure Google/Apple OAuth")
		} else {
			log.Warn().Msg("no way to create an account is configured: guests are off and there is no sign-in method. Set PASSWORD_AUTH_ENABLED=true, configure Google/Apple OAuth, or set GUEST_AUTH_ENABLED=true")
		}
	}
}

type halfSetting struct {
	what    string
	missing []string
}

// halfSet finds features someone began to set up: some of the settings that
// only work together are there and others are missing, so the feature is off
// or fails at every use.
func (c *Config) halfSet() []halfSetting {
	value := map[string]string{}
	v, t := reflect.ValueOf(c).Elem(), reflect.TypeFor[Config]()
	for i := range t.NumField() {
		if t.Field(i).Type.Kind() == reflect.String {
			value[t.Field(i).Tag.Get("env")] = strings.TrimSpace(v.Field(i).String())
		}
	}
	groups := []struct {
		what     string
		settings []string
	}{
		{"Google sign-in", []string{"GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET"}},
		{"Apple sign-in", []string{"APPLE_CLIENT_ID", "APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY"}},
		{"web push", []string{"VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY"}},
		{"email through SES", []string{"AWS_SES_ACCESS_KEY_ID", "AWS_SES_SECRET_ACCESS_KEY", "AWS_SES_REGION"}},
		{"email through SMTP", []string{"SMTP_USERNAME", "SMTP_PASSWORD", "SMTP_HOST"}},
		{"email through SendGrid", []string{"SENDGRID_SMTP_USER", "SENDGRID_SMTP_PASS"}},
		{"email through Brevo", []string{"BREVO_SMTP_USER", "BREVO_SMTP_PASS"}},
		{"file storage", []string{"AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"}},
		{"App Store subscriptions", []string{"APPLE_IAP_BUNDLE_ID", "APPLE_IAP_PRODUCT_MONTHLY", "APPLE_IAP_PRODUCT_YEARLY"}},
		{"Play Store subscriptions", []string{"GOOGLE_PLAY_SERVICE_ACCOUNT_JSON", "GOOGLE_PLAY_PACKAGE_NAME", "GOOGLE_PLAY_PRODUCT_MONTHLY", "GOOGLE_PLAY_PRODUCT_YEARLY"}},
	}
	// The relay replaces a server's own Firebase and APNs settings.
	if c.PushRelayURL == "" {
		groups = append(groups, []struct {
			what     string
			settings []string
		}{
			{"phone notifications", []string{"FIREBASE_SERVICE_ACCOUNT_JSON", "FIREBASE_PROJECT_ID"}},
			{"iPhone widget refreshes", []string{"APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID"}},
		}...)
	}
	// Set alone these are whole: a region uses the machine's own AWS role, a
	// mail server of one's own may ask for no password.
	alone := map[string]string{"email through SES": "AWS_SES_REGION", "email through SMTP": "SMTP_HOST"}
	var found []halfSetting
	for _, g := range groups {
		var set, missing []string
		for _, name := range g.settings {
			if value[name] == "" {
				missing = append(missing, name)
			} else {
				set = append(set, name)
			}
		}
		if len(set) == 0 || len(missing) == 0 || len(set) == 1 && set[0] == alone[g.what] {
			continue
		}
		found = append(found, halfSetting{g.what, missing})
	}
	return found
}

// misnamedSettings finds environment variables that end in the name of a
// setting that is not set itself, such as PRODUCTION_FIREBASE_PROJECT_NUMBER:
// the value is there and the server runs without it. Each is the name found
// and the one that is read.
func misnamedSettings(environ []string) [][2]string {
	set := make(map[string]bool, len(environ))
	for _, entry := range environ {
		if name, value, _ := strings.Cut(entry, "="); value != "" {
			set[name] = true
		}
	}
	var found [][2]string
	t := reflect.TypeFor[Config]()
	for i := range t.NumField() {
		read := t.Field(i).Tag.Get("env")
		// A short name (PORT) ends many that have nothing to do with it.
		if strings.Count(read, "_") < 2 || set[read] {
			continue
		}
		for name := range set {
			if strings.HasSuffix(name, "_"+read) {
				found = append(found, [2]string{name, read})
			}
		}
	}
	slices.SortFunc(found, func(a, b [2]string) int { return strings.Compare(a[0], b[0]) })
	return found
}

// MaskSecrets returns a copy of the config with every field tagged
// secret:"true" replaced, for the startup log and the admin config dump.
func (c Config) MaskSecrets() Config {
	masked := c
	v := reflect.ValueOf(&masked).Elem()
	for i := 0; i < v.NumField(); i++ {
		if v.Type().Field(i).Tag.Get("secret") == "true" {
			v.Field(i).SetString(mask(v.Field(i).String()))
		}
	}
	return masked
}

// EmailConfigured reports whether any email provider is set up, which is
// what decides whether password sign-up verifies the address and whether
// password reset is offered. It gates on settings without a struct default:
// SMTP_HOST, the SES region, or the SendGrid/Brevo credentials. Their hosts
// default to non-empty values, so gating on those would report email on for
// a fresh self-host that never configured any.
// ErrorReportingDSN is the Sentry/GlitchTip DSN to report to: SENTRY_DSN, else
// GLITCHTIP_DSN. Empty means error reporting is off and nothing is sent.
func (c *Config) ErrorReportingDSN() string {
	if c.SentryDSN != "" {
		return c.SentryDSN
	}
	return c.GlitchTipDSN
}

// GuestStartOn reports whether a signed-out device may start as a guest
// without an invite: guest accounts on, GUEST_START_ENABLED on and
// SIGNUP_MODE open (an invite-only or closed server refuses a new guest
// without a working invite, D-79).
func (c *Config) GuestStartOn() bool {
	return c.GuestAuthEnabled && c.GuestStartEnabled && (c.SignupMode == "" || c.SignupMode == "open")
}

// StaffroomKeys reads STAFFROOM_PUBLIC_KEY: raw Ed25519 public keys in base64,
// separated by commas, so a new key is taken up before the old one goes.
func (c *Config) StaffroomKeys() ([]ed25519.PublicKey, error) {
	var keys []ed25519.PublicKey
	for part := range strings.SplitSeq(c.StaffroomPublicKey, ",") {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		raw, err := base64.RawURLEncoding.DecodeString(strings.TrimRight(strings.NewReplacer("+", "-", "/", "_").Replace(part), "="))
		if err != nil || len(raw) != ed25519.PublicKeySize {
			return nil, fmt.Errorf("STAFFROOM_PUBLIC_KEY must hold Ed25519 public keys, 32 bytes each in base64, separated by commas")
		}
		keys = append(keys, ed25519.PublicKey(raw))
	}
	return keys, nil
}

func (c *Config) EmailConfigured() bool {
	return strings.TrimSpace(c.SMTPHost) != "" || c.SESRegion != "" ||
		c.SendGridSMTPUser != "" || c.BrevoSMTPUser != ""
}

// AppleIAPEnabled reports whether Apple In-App Purchase verification is
// configured. Mobile IAP is independent of the Polar web checkout: a server can
// run one, both, or neither.
func (c *Config) AppleIAPEnabled() bool {
	return c.AppleIAPBundleID != "" && c.AppleIAPProductMonthly != "" &&
		c.AppleIAPProductYearly != ""
}

// GoogleIAPEnabled reports whether Google Play purchase verification is
// configured.
func (c *Config) GoogleIAPEnabled() bool {
	return c.GooglePlayServiceAccountJSON != "" && c.GooglePlayPackageName != "" &&
		c.GooglePlaySubscriptionID != "" && c.GooglePlayProductMonthly != "" &&
		c.GooglePlayProductYearly != ""
}

func (c *Config) Validate() error {
	if c.Port != "" {
		if _, err := strconv.Atoi(c.Port); err != nil {
			return fmt.Errorf("invalid PORT: %w", err)
		}
	}
	switch c.SignupMode {
	case "", "open", "invite", "closed":
	default:
		return fmt.Errorf("invalid SIGNUP_MODE: must be open, invite, or closed")
	}
	validEnvs := map[string]bool{"development": true, "staging": true, "production": true}
	if !validEnvs[c.Environment] {
		return fmt.Errorf("invalid ENVIRONMENT: must be development, staging, or production")
	}
	if c.Environment == "production" && (c.SecretKey == "dev-only-insecure-key-do-not-use-in-prod" || c.SessionSecretKey == "dev-only-insecure-key-do-not-use-in-prod") {
		return fmt.Errorf("refusing to start in production with default dev secret keys — set SECRET_KEY and SESSION_SECRET_KEY in environment")
	}
	if c.Environment == "production" {
		frontendURL, err := url.Parse(c.FrontendURL)
		if err != nil || frontendURL.Host == "" || (frontendURL.Scheme != "http" && frontendURL.Scheme != "https") {
			return fmt.Errorf("FRONTEND_URL must be an absolute http(s) origin in production")
		}
		host := strings.ToLower(frontendURL.Hostname())
		if host == "localhost" || strings.HasSuffix(host, ".localhost") {
			return fmt.Errorf("FRONTEND_URL must not use localhost in production")
		}
		if ip := net.ParseIP(host); ip != nil && ip.IsLoopback() {
			return fmt.Errorf("FRONTEND_URL must not use a loopback address in production")
		}
	}
	if c.FirebaseAppCheckRequired && strings.TrimSpace(c.FirebaseProjectNumber) == "" {
		return fmt.Errorf("FIREBASE_PROJECT_NUMBER is required when Firebase App Check is enabled")
	}
	if c.FirebaseAppCheckRequired && strings.TrimSpace(c.FirebaseAppCheckAllowedAppIDs) == "" {
		return fmt.Errorf("FIREBASE_APP_CHECK_ALLOWED_APP_IDS is required when Firebase App Check is enabled")
	}
	if c.FirebaseAppCheckRequired {
		// An app id names its project (1:<project number>:android:...). One of
		// another project, or a number with a digit missing, refuses every phone.
		project := strings.TrimSpace(c.FirebaseProjectNumber)
		for id := range strings.SplitSeq(c.FirebaseAppCheckAllowedAppIDs, ",") {
			if id = strings.TrimSpace(id); id != "" && !strings.HasPrefix(id, "1:"+project+":") {
				return fmt.Errorf("FIREBASE_APP_CHECK_ALLOWED_APP_IDS has %q, which is not an app of project %q (FIREBASE_PROJECT_NUMBER): an app id looks like 1:%s:android:0123abcd", id, project, project)
			}
		}
	}
	if c.PushRelayURL != "" {
		relayURL, err := url.Parse(c.PushRelayURL)
		if err != nil || relayURL.Host == "" || (relayURL.Scheme != "https" && !(relayURL.Scheme == "http" && isLoopbackHost(relayURL.Hostname()))) {
			return fmt.Errorf("PUSH_RELAY_URL must be an https URL")
		}
	}
	if (c.StaffroomURL == "") != (c.StaffroomMetricsKey == "") {
		return fmt.Errorf("STAFFROOM_URL and STAFFROOM_METRICS_KEY must be set together")
	}
	if c.StaffroomURL != "" {
		u, err := url.Parse(c.StaffroomURL)
		if err != nil || u.Host == "" || (u.Scheme != "https" && !(u.Scheme == "http" && isLoopbackHost(u.Hostname()))) {
			return fmt.Errorf("STAFFROOM_URL must be an https URL")
		}
	}
	if keys, err := c.StaffroomKeys(); err != nil {
		return err
	} else if u, _ := url.Parse(c.PublicAPIURL); len(keys) > 0 && (u == nil || u.Host == "") {
		return fmt.Errorf("STAFFROOM_PUBLIC_KEY needs PUBLIC_API_URL: each request is signed for one server")
	}
	if c.SecretKey != "" && c.SecretKey == c.SessionSecretKey {
		return fmt.Errorf("SECRET_KEY and SESSION_SECRET_KEY must be different")
	}

	// Checked here rather than where the handler is built, because that
	// happens after the database is up and the job runner has started — so a
	// malformed secret killed a booted process instead of failing config
	// validation, and the container crash-looped in production on 2026-08-21.
	//
	// The verifier takes the secret exactly as the Polar dashboard shows it,
	// whichever signing scheme Polar picked for it, so the only way to fail
	// here is a value that is not a secret at all.
	if c.PolarWebhookSecret != "" {
		if _, err := polar.NewWebhookVerifier(c.PolarWebhookSecret); err != nil {
			return fmt.Errorf("POLAR_WEBHOOK_SECRET is not usable (%w) — paste the whsec_ value from the Polar dashboard verbatim", err)
		}
	}
	switch strings.ToLower(strings.TrimSpace(c.SMTPTLS)) {
	case "", "starttls", "tls", "none":
	default:
		return fmt.Errorf("invalid SMTP_TLS %q: must be starttls, tls, or none", c.SMTPTLS)
	}
	if strings.TrimSpace(c.SMTPHost) != "" && c.SMTPPort <= 0 {
		return fmt.Errorf("SMTP_PORT must be a positive port number when SMTP_HOST is set")
	}
	if (c.GooglePubSubAudience == "") != (c.GooglePubSubServiceAccount == "") {
		return fmt.Errorf("GOOGLE_PUBSUB_AUDIENCE and GOOGLE_PUBSUB_SERVICE_ACCOUNT must be set together")
	}
	switch strings.ToLower(c.AppleIAPEnvironment) {
	case "", "production", "sandbox", "both":
	default:
		return fmt.Errorf("invalid APPLE_IAP_ENVIRONMENT: must be Production, Sandbox, or Both")
	}
	if c.AppleIAPEnabled() && strings.ToLower(c.AppleIAPEnvironment) != "sandbox" && c.AppleIAPAppID <= 0 {
		return fmt.Errorf("production Apple IAP requires APPLE_IAP_APP_ID")
	}
	if c.GoogleIAPEnabled() && (c.GooglePubSubAudience == "" || c.GooglePubSubServiceAccount == "") {
		return fmt.Errorf("Google IAP requires authenticated RTDN: set GOOGLE_PUBSUB_AUDIENCE and GOOGLE_PUBSUB_SERVICE_ACCOUNT")
	}
	return nil
}

func setField(field reflect.Value, tag reflect.StructTag, raw string) error {
	defaultVal := tag.Get("default")

	val := raw
	if val == "" {
		val = defaultVal
	}

	switch field.Kind() {
	case reflect.String:
		field.SetString(val)
	case reflect.Int:
		if val == "" {
			field.SetInt(0)
			return nil
		}
		i, err := strconv.Atoi(val)
		if err != nil {
			return fmt.Errorf("invalid integer value %q: %w", val, err)
		}
		field.SetInt(int64(i))
	case reflect.Bool:
		if val == "" {
			field.SetBool(false)
			return nil
		}
		b, err := strconv.ParseBool(val)
		if err != nil {
			return fmt.Errorf("invalid boolean value %q: %w", val, err)
		}
		field.SetBool(b)
	case reflect.Float64:
		if val == "" {
			field.SetFloat(0)
			return nil
		}
		f, err := strconv.ParseFloat(val, 64)
		if err != nil {
			return fmt.Errorf("invalid float value %q: %w", val, err)
		}
		field.SetFloat(f)
	default:
		return fmt.Errorf("unsupported kind %s", field.Kind())
	}
	return nil
}

func mask(s string) string {
	if s == "" {
		return ""
	}
	return "***"
}

// isLoopbackHost reports whether host is localhost or a loopback address.
func isLoopbackHost(host string) bool {
	if strings.EqualFold(host, "localhost") {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}
