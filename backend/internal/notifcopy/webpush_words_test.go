package notifcopy

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// What a browser shows for a push, run in node: the Monday summary came as a
// blank "mitlist" notification, because its strings were not in the
// generated catalog, and the words followed the browser's language, not the
// one chosen in the app.
func TestWebPushShowsTheWordsInTheAppsLanguage(t *testing.T) {
	node, err := exec.LookPath("node")
	if err != nil {
		t.Skip("node is not installed")
	}
	web := filepath.Join("..", "..", "..", "frontend", "web")
	worker, err := os.ReadFile(filepath.Join(web, "service_worker.js"))
	if err != nil {
		t.Skip("the web app is not in this checkout:", err)
	}
	catalog, err := os.ReadFile(filepath.Join(web, "notification_copy.js"))
	require.NoError(t, err)

	type shown struct{ Title, Body string }
	week := func(group string) models.NotificationCopy {
		return *models.NewNotificationCopy("weekly_week", map[string]string{
			"group_name": group, "chores_done": "6", "items_bought": "14", "meals_ahead": "4",
			"bills": `[{"name":"Rent","due":"2027-01-01"}]`,
		})
	}
	var sent []map[string]any
	var want []shown
	for _, language := range []string{"en", "de", "fr", "es", "nl"} {
		for _, copy := range []models.NotificationCopy{week("Flat 4B"), week("")} {
			title, body, ok := Render(language, copy)
			require.True(t, ok)
			want = append(want, shown{title, body})
			sent = append(sent, map[string]any{"title": "server", "body": "server", "data": map[string]any{"copy": copy, "language": language}})
		}
	}
	encoded, err := json.Marshal(sent)
	require.NoError(t, err)

	// The browser speaks a language the app does not: the app's choice decides.
	script := "globalThis.self = globalThis;\n" +
		"Object.defineProperty(globalThis, 'navigator', { value: { language: 'es-ES' } });\n" +
		"const handlers = {}, shown = [], done = [];\n" +
		"globalThis.clients = { matchAll: async () => [] };\n" +
		"globalThis.registration = { showNotification: (title, o) => shown.push({ Title: title, Body: o.body }) };\n" +
		"globalThis.importScripts = () => {};\n" +
		"globalThis.addEventListener = (name, f) => { handlers[name] = f; };\n" +
		string(catalog) + "\n" + string(worker) +
		"\nfor (const d of " + string(encoded) + ") handlers.push({ data: { json: () => d }, waitUntil: p => done.push(p) });\n" +
		"Promise.all(done).then(() => console.log(JSON.stringify(shown)));\n"
	cmd := exec.Command(node, "-")
	cmd.Stdin = strings.NewReader(script)
	out, err := cmd.CombinedOutput()
	require.NoError(t, err, string(out))
	var got []shown
	require.NoError(t, json.Unmarshal(out, &got), string(out))
	require.Equal(t, want, got)
}
