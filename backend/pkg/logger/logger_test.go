package logger

import (
	"testing"

	"github.com/rs/zerolog"
)

// LOG_LEVEL decides what is written, in the spellings deployments use;
// unset or unknown keeps the environment's level.
func TestNew_HonoursLogLevel(t *testing.T) {
	before := zerolog.GlobalLevel()
	t.Cleanup(func() { zerolog.SetGlobalLevel(before) })

	cases := []struct {
		env, level string
		want       zerolog.Level
	}{
		{"production", "", zerolog.InfoLevel},
		{"development", "", zerolog.DebugLevel},
		{"production", "WARNING", zerolog.WarnLevel},
		{"production", "warn", zerolog.WarnLevel},
		{"production", "ERROR", zerolog.ErrorLevel},
		{"development", "INFO", zerolog.InfoLevel},
		{"production", "DEBUG", zerolog.DebugLevel},
		{"production", "loud", zerolog.InfoLevel},
	}
	for _, c := range cases {
		New(c.env, WithLevel(c.level))
		if got := zerolog.GlobalLevel(); got != c.want {
			t.Errorf("New(%q, WithLevel(%q)): level %s, want %s", c.env, c.level, got, c.want)
		}
	}
}
