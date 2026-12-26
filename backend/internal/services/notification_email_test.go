package services

import (
	"os"
	"regexp"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

// A notification's email says the news, opens what it is about, and says how
// to have no more of them, in the person's language.
func TestNotificationEmailLeadsSomewhereAndCanBeSwitchedOff(t *testing.T) {
	s := &NotificationService{}
	s.SetWebApp("https://home.example/")
	payload := models.NotificationPayload{Screen: "expenseDetail", ID: "e1", GroupID: "g1"}
	seen := map[string]bool{}
	for _, lang := range validation.SupportedLanguages {
		subject, text := s.emailText(lang, "Groceries", "Anna paid", models.NotificationTypeExpenseCreated, payload)
		require.Equal(t, "Groceries", subject)
		require.True(t, strings.HasPrefix(text, "Anna paid\n\n"), text)
		require.Contains(t, text, "\nhttps://home.example/money?group=g1&item=e1&tab=timeline\n")
		require.True(t, strings.HasSuffix(text, "\nhttps://home.example/you/notification-preferences\n"), text)
		require.False(t, seen[text], "%s says it in another language", lang)
		seen[text] = true

		_, text = s.emailText(lang, "t", "b", models.NotificationTypeMovedOut, payload)
		require.NotContains(t, text, "notification-preferences", "no switch holds this one")
	}
	_, text := (&NotificationService{}).emailText("en", "t", "b", models.NotificationTypeExpenseCreated, payload)
	require.Equal(t, "b\n", text, "a server without a web app promises no link")
}

// The page an email opens is the one a push's tap opens.
func TestNotificationPathKnowsEveryScreenThePushKnows(t *testing.T) {
	worker, err := os.ReadFile("../../../frontend/web/service_worker.js")
	require.NoError(t, err)
	from := strings.Index(string(worker), "function urlForPayload")
	require.Positive(t, from)
	screens := regexp.MustCompile("case '(\\w+)':\\s+(?:path = [^/']*)?['`]?([^'`$?;]*)").FindAllStringSubmatch(string(worker)[from:], -1)
	require.GreaterOrEqual(t, len(screens), 9)
	for _, screen := range screens {
		path := notificationPath(models.NotificationPayload{Screen: screen[1], ID: "x", GroupID: "g"})
		require.NotEqual(t, "/", path, "%s has a page", screen[1])
		require.Contains(t, path, "?group=g", "the app opens the right household")
		if screen[2] != "" {
			require.True(t, strings.HasPrefix(path, screen[2]), "%s: %s, the push opens %s", screen[1], path, screen[2])
		}
	}
	require.Equal(t, "/", notificationPath(models.NotificationPayload{Screen: "something new", GroupID: "g"}))
	require.Equal(t, "/home/pinwall?group=g&note=x", notificationPath(models.NotificationPayload{Screen: "householdHub", EntityType: "pinwall_post", ID: "x", GroupID: "g"}))
}
