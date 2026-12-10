// Package validation provides common input validation helpers for mitlist.
package validation

import (
	"fmt"
	"net/mail"
	"strings"
	"unicode/utf8"
)

// Limits for common string fields.
const (
	MaxEmailLength       = 254
	MaxPasswordLength    = 72
	MaxNameLength        = 100
	MaxTitleLength       = 200
	MaxDescriptionLength = 2000
	MaxContentLength     = 10000
	MaxListNameLength    = 100
	MaxItemNameLength    = 200
	MaxGroupNameLength   = 100
	MinPasswordLength    = 10
)

// NewFieldError creates a validation error for a specific field.
func NewFieldError(field, message string) error {
	return fieldError{field: field, message: message}
}

type fieldError struct {
	field   string
	message string
}

func (e fieldError) Error() string {
	return e.message
}

// Email validates that s is a non-empty, reasonably-well-formed email address.
func Email(s string) error {
	if strings.TrimSpace(s) == "" {
		return NewFieldError("email", "email is required")
	}
	if utf8.RuneCountInString(s) > MaxEmailLength {
		return NewFieldError("email", "email too long")
	}
	addr, err := mail.ParseAddress(s)
	if err != nil || addr.Address != strings.TrimSpace(s) {
		return NewFieldError("email", "invalid email format")
	}
	return nil
}

// NormalizeEmail returns the canonical identity used for storage, lookup, and
// throttling. Domain and local-part casing are treated case-insensitively by
// mitlist to avoid duplicate and rate-limit-bypass identities.
func NormalizeEmail(s string) string {
	return strings.ToLower(strings.TrimSpace(s))
}

// Password validates a new password: at least MinPasswordLength characters,
// and nothing else about what they are (D-23, length only, no composition
// rules).
//
// Every flow that *sets* a password routes through here (registration, change,
// reset confirmation, account claim, guest conversion). Login does not, so a
// shorter password chosen under an older rule keeps working; the rule applies
// only when a new password is chosen.
func Password(s string) error {
	if utf8.RuneCountInString(s) < MinPasswordLength {
		return NewFieldError("password", fmt.Sprintf("password must be at least %d characters", MinPasswordLength))
	}
	// Length is measured in bytes because bcrypt silently truncates input past
	// 72 bytes; a rune-based limit would let a multi-byte password lose
	// characters without the user ever being told.
	if len(s) > MaxPasswordLength {
		return NewFieldError("password", "password too long")
	}

	return nil
}

// RequiredString validates that s is non-empty after trimming.
func RequiredString(s, field string) error {
	if strings.TrimSpace(s) == "" {
		return NewFieldError(field, field+" is required")
	}
	return nil
}

// MaxLength validates that s does not exceed max runes.
func MaxLength(s string, max int, field string) error {
	if utf8.RuneCountInString(s) > max {
		return NewFieldError(field, field+" too long")
	}
	return nil
}

// Name validates a personal or display name.
func Name(s, field string) error {
	if err := RequiredString(s, field); err != nil {
		return err
	}
	return MaxLength(s, MaxNameLength, field)
}

// SupportedLanguages are the app's UI languages (frontend/lib/l10n), which
// are also the languages server-sent email is written in.
var SupportedLanguages = []string{"en", "de", "es", "fr", "nl"}

// Language validates a stored UI language code: one of SupportedLanguages.
func Language(code, field string) error {
	for _, supported := range SupportedLanguages {
		if code == supported {
			return nil
		}
	}
	return NewFieldError(field, field+" must be one of "+strings.Join(SupportedLanguages, ", "))
}
