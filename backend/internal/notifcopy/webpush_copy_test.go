package notifcopy

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

// notification_copy.js must hold the app's current wording.
func TestWebPushCatalogMatchesTheAppsTranslations(t *testing.T) {
	l10n := filepath.Join("..", "..", "..", "frontend", "lib", "l10n")
	if _, err := os.Stat(l10n); err != nil {
		t.Skip("the app's translations are not in this checkout:", l10n)
	}
	want, err := GenerateWebPush(l10n)
	require.NoError(t, err)
	got, err := os.ReadFile(filepath.Join("..", "..", "..", "frontend", "web", "notification_copy.js"))
	require.NoError(t, err)
	require.Equal(t, string(want), string(got),
		"frontend/web/notification_copy.js is stale: run go run ./cmd/notifcopy-gen from backend/")
}

// A browser shows a web push in the words of the web app's service worker.
// They must be the app's own words in every language: a hand-kept copy
// drifted (French said "vous" where the app says "tu", a settlement with a
// former member had no words at all).
func TestWebPushUsesTheAppsWords(t *testing.T) {
	l10n := filepath.Join("..", "..", "..", "frontend", "lib", "l10n")
	web := filepath.Join("..", "..", "..", "frontend", "web")
	if _, err := os.Stat(web); err != nil {
		t.Skip("the web app is not in this checkout:", web)
	}
	var worker strings.Builder
	scripts, err := filepath.Glob(filepath.Join(web, "*.js"))
	require.NoError(t, err)
	for _, path := range scripts {
		raw, err := os.ReadFile(path)
		require.NoError(t, err)
		worker.Write(raw)
	}
	for _, language := range []string{"en", "de", "es", "fr", "nl"} {
		raw, err := os.ReadFile(filepath.Join(l10n, "app_"+language+".arb"))
		require.NoError(t, err)
		var arb map[string]any
		require.NoError(t, json.Unmarshal(raw, &arb))
		for _, key := range catalogKeys {
			if !strings.HasPrefix(key, "notification") && key != "pinwallPhotoNote" {
				continue
			}
			message, ok := arb[key].(string)
			if !ok {
				continue
			}
			quoted, err := json.Marshal(message)
			require.NoError(t, err)
			require.Contains(t, worker.String(), string(quoted), "%s %s", language, key)
		}
	}
}
