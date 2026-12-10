package validation

import (
	"strings"
	"testing"
)

func TestEmail(t *testing.T) {
	tests := []struct {
		name    string
		input   string
		wantErr bool
	}{
		{"valid", "user@example.com", false},
		{"valid with plus", "user+tag@example.com", false},
		{"empty", "", true},
		{"whitespace", "   ", true},
		{"no at", "userexample.com", true},
		{"too long", strings.Repeat("a", 250) + "@example.com", true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := Email(tt.input)
			if (err != nil) != tt.wantErr {
				t.Fatalf("Email(%q) error = %v, wantErr %v", tt.input, err, tt.wantErr)
			}
		})
	}
}

func TestPassword(t *testing.T) {
	tests := []struct {
		name    string
		input   string
		wantErr bool
	}{
		// D-23: at least 10 characters, length only.
		{"ten plain letters", "correcthor", false},
		{"nine characters", "Passw0rd!", true},
		{"a long passphrase", "correct horse battery staple", false},
		{"ten characters counted, not bytes", "ääääääääää", false},
		{"nine multi-byte characters", "äääääääää", true},
		{"72 bytes", strings.Repeat("a", 72), false},
		{"over bcrypt's 72 bytes", strings.Repeat("a", 73), true},
		{"too long", strings.Repeat("a", 129), true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := Password(tt.input)
			if (err != nil) != tt.wantErr {
				t.Fatalf("Password(%q) error = %v, wantErr %v", tt.input, err, tt.wantErr)
			}
		})
	}
}

func TestRequiredString(t *testing.T) {
	if err := RequiredString("", "name"); err == nil {
		t.Fatal("expected error for empty string")
	}
	if err := RequiredString("  ", "name"); err == nil {
		t.Fatal("expected error for whitespace-only string")
	}
	if err := RequiredString("hello", "name"); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestMaxLength(t *testing.T) {
	if err := MaxLength("hello", 10, "field"); err != nil {
		t.Fatal("expected no error")
	}
	if err := MaxLength("hello world", 5, "field"); err == nil {
		t.Fatal("expected error for exceeding max length")
	}
}

func TestName(t *testing.T) {
	if err := Name("Alice", "first_name"); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if err := Name("", "first_name"); err == nil {
		t.Fatal("expected error for empty name")
	}
	if err := Name(strings.Repeat("a", 101), "first_name"); err == nil {
		t.Fatal("expected error for name too long")
	}
}

func TestLanguage(t *testing.T) {
	for _, ok := range SupportedLanguages {
		if err := Language(ok, "language"); err != nil {
			t.Errorf("Language(%q) = %v, want nil", ok, err)
		}
	}
	for _, bad := range []string{"", "EN", "de-DE", "it", "english"} {
		if err := Language(bad, "language"); err == nil {
			t.Errorf("Language(%q) accepted", bad)
		}
	}
}
