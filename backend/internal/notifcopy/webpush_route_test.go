package notifcopy

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

// A tap on a web push opens what the app opens for the same notification
// (frontend/lib/utils/notification_navigation.dart), in the household the
// push is about: it opened the plain Money or Home tab of whichever household
// was current. The service worker runs in node; without node the test skips.
func TestWebPushTapOpensTheAppsPage(t *testing.T) {
	node, err := exec.LookPath("node")
	if err != nil {
		t.Skip("node is not installed")
	}
	worker, err := os.ReadFile(filepath.Join("..", "..", "..", "frontend", "web", "service_worker.js"))
	if err != nil {
		t.Skip("the web app is not in this checkout:", err)
	}
	const g = "11111111-1111-4111-8111-111111111111"
	cases := []struct {
		payload map[string]string
		want    string
	}{
		{map[string]string{"screen": "settlements", "id": "s1", "group_id": g}, "/money?tab=settlements&item=s1&group=" + g},
		{map[string]string{"screen": "expenseDetail", "id": "e1", "group_id": g}, "/money?tab=timeline&item=e1&group=" + g},
		{map[string]string{"screen": "expenseDetail"}, "/money?tab=timeline"},
		{map[string]string{"screen": "householdHub", "entity_type": "pinwall_post", "id": "p1", "group_id": g}, "/home/pinwall?note=p1&group=" + g},
		{map[string]string{"screen": "householdHub", "group_id": g}, "/home?group=" + g},
		{map[string]string{"screen": "listDetail", "id": "l1", "group_id": g}, "/lists/l1?group=" + g},
		{map[string]string{"screen": "choreDetail", "id": "c1", "group_id": g}, "/chores?item=c1&group=" + g},
		{map[string]string{"screen": "choreDetail", "id": "c1", "group_id": g, "copy": `{"template":"chores_today"}`}, "/chores?group=" + g},
		{map[string]string{"screen": "recipeDetail", "id": "r1", "group_id": g}, "/recipes/r1?group=" + g},
		{map[string]string{"screen": "mealPlan", "group_id": g}, "/recipes/meal-plan?group=" + g},
		{map[string]string{"screen": "recurringExpenses", "group_id": g}, "/money/recurring?group=" + g},
		{map[string]string{"screen": "weeklySummary", "group_id": g}, "/weekly-summary/" + g + "?group=" + g},
		{map[string]string{"screen": "weeklySummary"}, "/home"},
		{map[string]string{"url": "/lists"}, "/lists"},
	}
	payloads := make([]map[string]string, len(cases))
	for i, c := range cases {
		payloads[i] = c.payload
	}
	encoded, err := json.Marshal(payloads)
	require.NoError(t, err)

	script := "globalThis.self = globalThis;\n" +
		"globalThis.importScripts = () => {};\n" +
		"globalThis.addEventListener = () => {};\n" +
		string(worker) +
		"\nconsole.log(JSON.stringify(" + string(encoded) + ".map(urlForPayload)));\n"
	cmd := exec.Command(node, "-")
	cmd.Stdin = strings.NewReader(script)
	out, err := cmd.CombinedOutput()
	require.NoError(t, err, string(out))
	var got []string
	require.NoError(t, json.Unmarshal(out, &got), string(out))
	require.Len(t, got, len(cases))
	for i, c := range cases {
		require.Equal(t, c.want, got[i], "%v", c.payload)
	}
}

// A tap on a push while the web app is open brings that page to the right
// place. One open since before notifications were turned on is not the
// worker's yet and refuses to be moved: the tap did nothing at all, and now
// opens a new page.
func TestWebPushTapOpensAPageWhenTheOpenOneRefuses(t *testing.T) {
	node, err := exec.LookPath("node")
	if err != nil {
		t.Skip("node is not installed")
	}
	worker, err := os.ReadFile(filepath.Join("..", "..", "..", "frontend", "web", "service_worker.js"))
	if err != nil {
		t.Skip("the web app is not in this checkout:", err)
	}
	script := "globalThis.self = globalThis;\n" +
		"globalThis.importScripts = () => {};\n" +
		"const handlers = {};\n" +
		"globalThis.addEventListener = (name, f) => { handlers[name] = f; };\n" +
		string(worker) + `
async function tap(client) {
  const did = [];
  globalThis.clients = {
    matchAll: async () => (client ? [client(did)] : []),
    openWindow: async url => { did.push('opened ' + url); },
  };
  let done;
  handlers.notificationclick({ notification: { close() {}, data: { screen: 'mealPlan' } }, waitUntil: p => { done = p; } });
  await done;
  return did.join(', ');
}
(async () => {
  const moves = did => ({ navigate: async url => { did.push('moved ' + url); return { focus: async () => { did.push('shown'); } }; } });
  const refuses = () => ({ navigate: async () => { throw new TypeError('not controlled'); } });
  console.log(JSON.stringify([await tap(moves), await tap(refuses), await tap(null)]));
})();
`
	cmd := exec.Command(node, "-")
	cmd.Stdin = strings.NewReader(script)
	out, err := cmd.CombinedOutput()
	require.NoError(t, err, string(out))
	require.JSONEq(t, `["moved /recipes/meal-plan, shown", "opened /recipes/meal-plan", "opened /recipes/meal-plan"]`, string(out))
}
