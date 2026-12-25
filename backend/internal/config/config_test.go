package config

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"reflect"
	"regexp"
	"strings"
	"testing"

	"github.com/rs/zerolog"
	"github.com/rs/zerolog/log"
)

// captureLog runs fn while redirecting the global zerolog logger to a buffer
// and returns everything it wrote. It restores the original logger afterward.
func captureLog(fn func()) string {
	var buf bytes.Buffer
	orig := log.Logger
	log.Logger = zerolog.New(&buf)
	defer func() { log.Logger = orig }()
	fn()
	return buf.String()
}

// TestLogIntegrationStatus verifies that LogIntegrationStatus never panics
// regardless of which fields are populated, and that email enablement is gated
// on credentials rather than the defaulted SMTP host fields.
func TestLogIntegrationStatus(t *testing.T) {
	t.Run("fully unconfigured", func(t *testing.T) {
		cfg := &Config{}
		cfg.LogIntegrationStatus() // must not panic
	})

	t.Run("fully configured", func(t *testing.T) {
		cfg := &Config{
			SendGridSMTPHost:             "smtp.sendgrid.net",
			SendGridSMTPUser:             "apikey",
			SESRegion:                    "eu-central-1",
			VapidPublicKey:               "BExamplePublicKey",
			VapidPrivateKey:              "ExamplePrivateKey",
			FirebaseProjectID:            "my-project",
			FirebaseServiceAccount:       `{"type":"service_account"}`,
			S3BucketName:                 "my-bucket",
			GoogleClientID:               "google-client-id.apps.googleusercontent.com",
			PasswordAuthEnabled:          true,
			SentryDSN:                    "https://abc@o123.ingest.sentry.io/456",
			FxRateAPIURL:                 "https://api.frankfurter.dev/v1",
			PolarAccessToken:             "polar_at_test",
			PolarWebhookSecret:           "whsec_test",
			AppleIAPBundleID:             "dev.mohamad.mitlist",
			AppleIAPAppID:                1234567890,
			AppleIAPProductMonthly:       "dev.mohamad.mitlist.premium.monthly",
			AppleIAPProductYearly:        "dev.mohamad.mitlist.premium.yearly",
			GooglePlayPackageName:        "dev.mohamad.mitlist",
			GooglePlayServiceAccountJSON: `{"type":"service_account"}`,
			GooglePlaySubscriptionID:     "premium",
			GooglePlayProductMonthly:     "premium-monthly",
			GooglePlayProductYearly:      "premium-yearly",
			GooglePubSubAudience:         "https://api.mitlist.me/webhooks/google",
			GooglePubSubServiceAccount:   "pubsub@project.iam.gserviceaccount.com",
		}
		out := captureLog(cfg.LogIntegrationStatus)
		if !strings.Contains(out, `"email":true`) {
			t.Errorf("expected email enabled when credentials set; got: %s", out)
		}
		if strings.Contains(out, "disabled_integrations") {
			t.Errorf("expected no disabled integrations for fully configured; got: %s", out)
		}
	})

	t.Run("error_tracing reported when DSN and sample rate set", func(t *testing.T) {
		cfg := &Config{SentryDSN: "https://abc@example.com/1", SentryTracesSampleRate: 0.1}
		out := captureLog(cfg.LogIntegrationStatus)
		if !strings.Contains(out, `"error_tracing":true`) {
			t.Errorf("expected error_tracing enabled; got: %s", out)
		}
	})

	t.Run("partial: only VAPID set", func(t *testing.T) {
		cfg := &Config{
			VapidPublicKey:  "BExamplePublicKey",
			VapidPrivateKey: "ExamplePrivateKey",
		}
		cfg.LogIntegrationStatus() // must not panic; several integrations in disabled list
	})

	// Regression guard for the defaulted-host bug: SendGridSMTPHost and
	// BrevoSMTPHost carry non-empty struct defaults, so gating email on the
	// hosts would always report email as enabled even with no credentials.
	// Email must be treated as DISABLED here.
	t.Run("default SMTP hosts but no credentials -> email disabled", func(t *testing.T) {
		cfg := &Config{
			SendGridSMTPHost: "smtp.sendgrid.net",         // default value, no creds
			BrevoSMTPHost:    "smtp-relay.sendinblue.com", // default value, no creds
		}
		out := captureLog(cfg.LogIntegrationStatus)
		if !strings.Contains(out, `"email":false`) {
			t.Errorf("expected email DISABLED when only default hosts present; got: %s", out)
		}
		if !strings.Contains(out, "disabled_integrations") {
			t.Errorf("expected disabled_integrations warning; got: %s", out)
		}
	})
}

// TestSetFieldFloat64 guards the float64 support added for SENTRY_TRACES_SAMPLE_RATE.
func TestSetFieldFloat64(t *testing.T) {
	tests := []struct {
		name    string
		raw     string
		def     string
		want    float64
		wantErr bool
	}{
		{name: "parses value", raw: "0.25", want: 0.25},
		{name: "empty falls back to default", raw: "", def: "0.1", want: 0.1},
		{name: "empty and no default is zero", raw: "", want: 0},
		{name: "invalid errors", raw: "notafloat", wantErr: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var f float64
			tag := reflect.StructTag(`default:"` + tc.def + `"`)
			err := setField(reflect.ValueOf(&f).Elem(), tag, tc.raw)
			if tc.wantErr {
				if err == nil {
					t.Fatalf("expected error, got nil")
				}
				return
			}
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if f != tc.want {
				t.Errorf("got %v, want %v", f, tc.want)
			}
		})
	}
}

func TestValidateRejectsSharedTokenSigningKey(t *testing.T) {
	cfg := &Config{
		Environment:      "development",
		SecretKey:        "same-key-value",
		SessionSecretKey: "same-key-value",
	}
	if err := cfg.Validate(); err == nil {
		t.Fatal("expected identical access and refresh signing keys to be rejected")
	}
}

// The secret exactly as the Polar dashboard shows it must pass validation —
// in both shapes Polar has issued. The raw, non-base64 shape used to pass
// validation and then kill the process later, where standard-webhooks decoded
// it; production crash-looped on that on 2026-08-21 and the secret was parked,
// which left every webhook answered with 503.
func TestValidateAcceptsPolarWebhookSecretAsIssued(t *testing.T) {
	cfg := &Config{
		Environment:        "development",
		SecretKey:          "access-key-value",
		SessionSecretKey:   "refresh-key-value",
		PolarWebhookSecret: "whsec_Ab3dEfGh1jKlMnOpQrStUvWxYz0123456789abcdefg",
	}
	if err := cfg.Validate(); err != nil {
		t.Fatalf("expected a pre-2026-09-08 Polar secret to be accepted verbatim, got %v", err)
	}

	cfg.PolarWebhookSecret = "whsec_" + base64.StdEncoding.EncodeToString([]byte("a-32-byte-standard-webhooks-key!"))
	if err := cfg.Validate(); err != nil {
		t.Fatalf("expected a Standard Webhooks secret to be accepted, got %v", err)
	}

	// Unset stays valid: billing is opt-in, and a self-hosted instance without
	// Polar must still boot.
	cfg.PolarWebhookSecret = ""
	if err := cfg.Validate(); err != nil {
		t.Fatalf("expected an unset secret to be accepted, got %v", err)
	}
}

func TestValidateProductionFrontendURL(t *testing.T) {
	tests := []struct {
		name        string
		frontendURL string
		wantErr     bool
	}{
		{name: "public https origin", frontendURL: "https://app.mitlist.me"},
		{name: "missing scheme", frontendURL: "app.mitlist.me", wantErr: true},
		{name: "default localhost", frontendURL: "http://localhost:5173", wantErr: true},
		{name: "loopback ip", frontendURL: "http://127.0.0.1:5173", wantErr: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			cfg := &Config{
				Environment:      "production",
				FrontendURL:      tc.frontendURL,
				SecretKey:        "production-access-secret",
				SessionSecretKey: "production-refresh-secret",
			}
			err := cfg.Validate()
			if tc.wantErr && err == nil {
				t.Fatal("expected validation error")
			}
			if !tc.wantErr && err != nil {
				t.Fatalf("unexpected validation error: %v", err)
			}
		})
	}
}

func TestValidateAppCheckRequiresProjectAndAppAllowlist(t *testing.T) {
	tests := []struct {
		name          string
		projectNumber string
		allowedAppIDs string
		wantErr       bool
	}{
		{name: "disabled needs no Firebase config"},
		{name: "missing project number", allowedAppIDs: "1:123:android:abc", wantErr: true},
		{name: "missing app allowlist", projectNumber: "123", wantErr: true},
		{name: "fully configured", projectNumber: "123", allowedAppIDs: "1:123:android:abc, 1:123:ios:def,"},
		{name: "project number with a digit missing", projectNumber: "12", allowedAppIDs: "1:123:android:abc", wantErr: true},
		{name: "one app of another project", projectNumber: "123", allowedAppIDs: "1:123:android:abc,1:456:ios:def", wantErr: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			cfg := &Config{
				Environment:                   "development",
				SecretKey:                     "access-secret",
				SessionSecretKey:              "refresh-secret",
				FirebaseAppCheckRequired:      tc.name != "disabled needs no Firebase config",
				FirebaseProjectNumber:         tc.projectNumber,
				FirebaseAppCheckAllowedAppIDs: tc.allowedAppIDs,
			}
			err := cfg.Validate()
			if tc.wantErr && err == nil {
				t.Fatal("expected validation error")
			}
			if !tc.wantErr && err != nil {
				t.Fatalf("unexpected validation error: %v", err)
			}
		})
	}
}

func TestValidateRejectsUnknownAppleIAPEnvironment(t *testing.T) {
	cfg := &Config{Environment: "development", AppleIAPEnvironment: "staging"}
	if err := cfg.Validate(); err == nil {
		t.Fatal("expected invalid Apple IAP environment to be rejected")
	}
}

func TestValidateRequiresAppleAppIDOutsideSandbox(t *testing.T) {
	cfg := &Config{
		Environment:            "development",
		AppleIAPEnvironment:    "Production",
		AppleIAPBundleID:       "me.mitlist",
		AppleIAPProductMonthly: "me.mitlist.premium.monthly",
		AppleIAPProductYearly:  "me.mitlist.premium.yearly",
	}
	if err := cfg.Validate(); err == nil {
		t.Fatal("expected production Apple IAP without an app Apple ID to be rejected")
	}
	cfg.AppleIAPEnvironment = "Sandbox"
	if err := cfg.Validate(); err != nil {
		t.Fatalf("sandbox Apple IAP should not require an app Apple ID: %v", err)
	}
}

func TestEmailConfigured(t *testing.T) {
	tests := []struct {
		name string
		cfg  Config
		want bool
	}{
		{name: "nothing set", cfg: Config{}, want: false},
		{name: "defaulted relay hosts only", cfg: Config{SendGridSMTPHost: "smtp.sendgrid.net", BrevoSMTPHost: "smtp-relay.sendinblue.com"}, want: false},
		{name: "generic SMTP host", cfg: Config{SMTPHost: "mail.example.org"}, want: true},
		{name: "blank generic SMTP host", cfg: Config{SMTPHost: "  "}, want: false},
		{name: "SES region", cfg: Config{SESRegion: "eu-central-1"}, want: true},
		{name: "SendGrid credentials", cfg: Config{SendGridSMTPUser: "apikey"}, want: true},
		{name: "Brevo credentials", cfg: Config{BrevoSMTPUser: "user"}, want: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := tt.cfg.EmailConfigured(); got != tt.want {
				t.Errorf("EmailConfigured() = %v, want %v", got, tt.want)
			}
		})
	}
}

func TestLogIntegrationStatus_WarnsWhenPasswordAuthHasNoEmail(t *testing.T) {
	const warning = "email verification and password reset are disabled because no email provider is configured"
	out := captureLog((&Config{PasswordAuthEnabled: true}).LogIntegrationStatus)
	if !strings.Contains(out, warning) {
		t.Errorf("missing no-email warning; got: %s", out)
	}
	out = captureLog((&Config{PasswordAuthEnabled: true, SMTPHost: "mail.example.org"}).LogIntegrationStatus)
	if strings.Contains(out, warning) {
		t.Errorf("no-email warning logged although SMTP_HOST is set; got: %s", out)
	}
	if !strings.Contains(out, `"email":true`) {
		t.Errorf("SMTP_HOST did not turn email on; got: %s", out)
	}
}

func TestMaskSecrets_SMTPPassword(t *testing.T) {
	masked := Config{SMTPPassword: "app-password"}.MaskSecrets()
	if masked.SMTPPassword != "***" {
		t.Errorf("SMTP_PASSWORD not masked: %q", masked.SMTPPassword)
	}
}

func TestValidateSMTPTLS(t *testing.T) {
	for _, mode := range []string{"", "starttls", "tls", "none", "TLS"} {
		cfg := &Config{Environment: "development", SMTPTLS: mode}
		if err := cfg.Validate(); err != nil {
			t.Errorf("SMTP_TLS=%q rejected: %v", mode, err)
		}
	}
	cfg := &Config{Environment: "development", SMTPTLS: "ssl"}
	if err := cfg.Validate(); err == nil {
		t.Error("SMTP_TLS=ssl accepted")
	}
	cfg = &Config{Environment: "development", SMTPHost: "mail.example.org", SMTPPort: 0}
	if err := cfg.Validate(); err == nil {
		t.Error("SMTP_HOST with port 0 accepted")
	}
}

// TestLogIntegrationStatusLocalStorage: local-disk storage counts as file
// storage only together with PUBLIC_API_URL, and the hint names what is missing.
func TestLogIntegrationStatusLocalStorage(t *testing.T) {
	out := captureLog((&Config{StorageLocalPath: "/data", PublicAPIURL: "https://api.example.test"}).LogIntegrationStatus)
	if !strings.Contains(out, `"file_storage":true`) {
		t.Errorf("expected file_storage on for local disk + PUBLIC_API_URL; got: %s", out)
	}

	out = captureLog((&Config{StorageLocalPath: "/data"}).LogIntegrationStatus)
	if !strings.Contains(out, `"file_storage":false`) || !strings.Contains(out, "PUBLIC_API_URL is empty") {
		t.Errorf("expected file_storage off with a PUBLIC_API_URL hint; got: %s", out)
	}

	out = captureLog((&Config{}).LogIntegrationStatus)
	if !strings.Contains(out, "STORAGE_LOCAL_PATH") {
		t.Errorf("expected the disabled hint to mention STORAGE_LOCAL_PATH; got: %s", out)
	}
}

// credentialSetting names the settings that hold a credential. A new one that
// matches must be masked; one that matches but is not a credential is listed
// in notCredentials.
var credentialSetting = regexp.MustCompile(`SECRET|PASS|TOKEN|PRIVATE|_P8$|_JSON$|DSN|DATABASE_URL|_API_KEY$`)

var notCredentials = map[string]bool{
	"TOKEN_ISSUER":   true,
	"TOKEN_AUDIENCE": true,
}

// The startup log and the admin config dump show every setting, so every
// credential in them must be masked: a private key in the container log is
// readable by whoever can read the logs.
func TestMaskSecretsHidesEveryCredential(t *testing.T) {
	var cfg Config
	v := reflect.ValueOf(&cfg).Elem()
	var credentials []string
	for i := 0; i < v.NumField(); i++ {
		env := v.Type().Field(i).Tag.Get("env")
		if env == "" || v.Field(i).Kind() != reflect.String {
			continue
		}
		v.Field(i).SetString("value-of-" + env)
		if credentialSetting.MatchString(env) && !notCredentials[env] {
			credentials = append(credentials, env)
		}
	}

	logged := captureLog(cfg.LogMasked)
	dumped, err := json.Marshal(cfg.MaskSecrets())
	if err != nil {
		t.Fatal(err)
	}
	for _, env := range credentials {
		if strings.Contains(logged, "value-of-"+env) {
			t.Errorf("%s is written to the startup log", env)
		}
		if strings.Contains(string(dumped), "value-of-"+env) {
			t.Errorf("%s is shown by the config dump", env)
		}
	}
}

func TestValidatePushRelayURL(t *testing.T) {
	for _, tc := range []struct {
		url string
		ok  bool
	}{
		{"", true},
		{"https://push.mitlist.me", true},
		{"http://localhost:8090", true},
		{"http://127.0.0.1:8090", true},
		{"http://push.example.org", false},
		{"push.mitlist.me", false},
		{"ftp://push.mitlist.me", false},
	} {
		cfg := &Config{Environment: "development", SecretKey: "a", SessionSecretKey: "b", PushRelayURL: tc.url}
		if err := cfg.Validate(); (err == nil) != tc.ok {
			t.Errorf("PUSH_RELAY_URL %q: got %v, want ok=%v", tc.url, err, tc.ok)
		}
	}
}

func TestLogIntegrationStatusPushRelay(t *testing.T) {
	out := captureLog((&Config{PushRelayURL: "https://push.mitlist.me"}).LogIntegrationStatus)
	if !strings.Contains(out, `"mobile_push":true`) || !strings.Contains(out, `"push_relay":true`) {
		t.Errorf("expected mobile push on through the relay; got: %s", out)
	}
	out = captureLog((&Config{}).LogIntegrationStatus)
	if !strings.Contains(out, `"push_relay":false`) || !strings.Contains(out, "PUSH_RELAY_URL") {
		t.Errorf("expected the relay off and named in the hint; got: %s", out)
	}
}

// Production ran for four months with its phone check set under a name
// nothing read, and every new guest on a phone was refused.
func TestLogIntegrationStatus_SaysWhenPhonesCannotStartAsGuests(t *testing.T) {
	const warning = "phones cannot start as guests"
	cfg := &Config{GuestAuthEnabled: true, TurnstileSecretKey: "s"}
	if out := captureLog(cfg.LogIntegrationStatus); !strings.Contains(out, warning) {
		t.Errorf("no warning with a browser check and no phone check: %s", out)
	}
	cfg.FirebaseAppCheckRequired = true
	if out := captureLog(cfg.LogIntegrationStatus); strings.Contains(out, warning) {
		t.Errorf("warned although phones can prove themselves: %s", out)
	}
	cfg = &Config{GuestAuthEnabled: true}
	if out := captureLog(cfg.LogIntegrationStatus); strings.Contains(out, warning) {
		t.Errorf("warned on a server that checks nobody: %s", out)
	}
}

func TestMisnamedSettings(t *testing.T) {
	got := misnamedSettings([]string{
		"PRODUCTION_FIREBASE_APP_CHECK_REQUIRED=true",
		"PRODUCTION_FIREBASE_PROJECT_ID=p", "FIREBASE_PROJECT_ID=p", // both: nothing is missing
		"OLD_FIREBASE_PROJECT_NUMBER=", // empty says nothing
		"SOME_PORT=1", "HOSTNAME=x", "PATH=/bin",
	})
	want := [][2]string{{"PRODUCTION_FIREBASE_APP_CHECK_REQUIRED", "FIREBASE_APP_CHECK_REQUIRED"}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

// A feature someone began to set up and that stays off says so where it is
// reported, not only written down.
func TestHalfSetSettingsAreReported(t *testing.T) {
	for _, tc := range []struct {
		cfg  Config
		want []halfSetting
	}{
		{Config{}, nil},
		{Config{SESRegion: "eu-central-1", SMTPHost: "mail.example.org", PushRelayURL: "https://push.example.org"}, nil},
		{Config{SESAccessKeyID: "id", SESSecretAccessKey: "s"}, []halfSetting{{"email through SES", []string{"AWS_SES_REGION"}}}},
		{Config{SESRegion: "eu-central-1", SESAccessKeyID: "id", SESSecretAccessKey: " "}, []halfSetting{{"email through SES", []string{"AWS_SES_SECRET_ACCESS_KEY"}}}},
		{Config{GoogleClientID: "id"}, []halfSetting{{"Google sign-in", []string{"GOOGLE_CLIENT_SECRET"}}}},
		{Config{FirebaseProjectID: "p"}, []halfSetting{{"phone notifications", []string{"FIREBASE_SERVICE_ACCOUNT_JSON"}}}},
		{Config{FirebaseProjectID: "p", PushRelayURL: "https://push.example.org"}, nil},
		{Config{APNSKeyP8: "k", APNSKeyID: "id"}, []halfSetting{{"iPhone widget refreshes", []string{"APNS_TEAM_ID"}}}},
	} {
		if got := tc.cfg.halfSet(); !reflect.DeepEqual(got, tc.want) {
			t.Errorf("got %v, want %v", got, tc.want)
		}
	}
	out := captureLog((&Config{GoogleClientID: "id"}).LogIntegrationStatus)
	if !strings.Contains(out, `"level":"error"`) || !strings.Contains(out, "GOOGLE_CLIENT_SECRET") {
		t.Errorf("not reported: %s", out)
	}
}
