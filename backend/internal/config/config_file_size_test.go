package config

import (
	"testing"
)

// loadWithFileSize loads the configuration with the two file size settings
// as given; an empty value leaves a setting unset.
func loadWithFileSize(t *testing.T, mb, bytes string) *Config {
	t.Helper()
	t.Setenv("DATABASE_URL", "postgres://localhost/mitlist")
	t.Setenv("SECRET_KEY", "secret-key-of-at-least-32-characters")
	t.Setenv("SESSION_SECRET_KEY", "another-key-of-at-least-32-characters")
	t.Setenv("ENVIRONMENT", "development")
	t.Setenv("MAX_FILE_SIZE_MB", mb)
	t.Setenv("MAX_FILE_SIZE_BYTES", bytes)
	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	return cfg
}

// MAX_FILE_SIZE_MB, the setting the example env file offers, limits uploads;
// MAX_FILE_SIZE_BYTES wins when both are set, and 10 MiB applies when neither is.
func TestMaxFileSizeFollowsEitherSetting(t *testing.T) {
	if got := loadWithFileSize(t, "50", "").MaxFileSizeBytes; got != 50<<20 {
		t.Errorf("MAX_FILE_SIZE_MB=50 gave a limit of %d bytes, want %d", got, 50<<20)
	}
	if got := loadWithFileSize(t, "50", "1000").MaxFileSizeBytes; got != 1000 {
		t.Errorf("MAX_FILE_SIZE_BYTES=1000 with MAX_FILE_SIZE_MB=50 gave %d bytes, want 1000", got)
	}
	if got := loadWithFileSize(t, "", "").MaxFileSizeBytes; got != 10<<20 {
		t.Errorf("no setting gave %d bytes, want %d", got, 10<<20)
	}
}
