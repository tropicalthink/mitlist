package services

import (
	"strings"
	"testing"
	"unicode/utf8"

	"github.com/stretchr/testify/assert"
)

// A long reminder is cut on a character, not a byte: cut inside "ü" it
// showed a replacement character before the ellipsis.
func TestReminderTitle_CutsOnACharacter(t *testing.T) {
	long := strings.Repeat("a", 79) + "über den Müll nachdenken"
	got := reminderTitle(long)
	assert.True(t, utf8.ValidString(got))
	assert.Equal(t, strings.Repeat("a", 79)+"ü…", got)
	assert.Equal(t, "short", reminderTitle("short"))
}
