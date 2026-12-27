package notifcopy

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// catalog_gen.go must hold the app's current wording, or phones would show
// pushes worded differently from the app's inbox.
func TestCatalogMatchesTheAppsTranslations(t *testing.T) {
	dir := filepath.Join("..", "..", "..", "frontend", "lib", "l10n")
	if _, err := os.Stat(dir); err != nil {
		t.Skip("the app's translations are not in this checkout:", dir)
	}
	want, err := Generate(dir)
	require.NoError(t, err)
	got, err := os.ReadFile("catalog_gen.go")
	require.NoError(t, err)
	require.Equal(t, string(want), string(got),
		"catalog_gen.go is stale: run go run ./cmd/notifcopy-gen from backend/")
}

// Every template the server sends renders in every app language, with no
// placeholder left unfilled.
func TestEveryTemplateRendersInEveryLanguage(t *testing.T) {
	params := map[string]string{
		"actor_name": "Anna", "group_name": "Home", "chore_name": "Bins", "chore_names": "Bins, Dishes", "area_names": "Kitchen", "list_name": "Groceries",
		"last_item_name": "Eggs", "item_count": "3", "item_names": "Milk, Bread, Eggs",
		"expense_name": "Rent", "expense_names": "Rent, Power", "expense_count": "2",
		"amount_minor": "2000", "currency": "EUR", "change_count": "2", "activity_count": "5",
		"content": "Call the plumber {today}", "reason": "currency", "other_name": "Sam",
	}
	templates := []string{
		models.NotificationTemplateChoreDueSoon, models.NotificationTemplateChoreDueToday,
		models.NotificationTemplateChoreOverdue, models.NotificationTemplateChoresToday,
		models.NotificationTemplateAreaToday, models.NotificationTemplateChoresAndAreaToday,
		models.NotificationTemplateListItemsAdded,
		models.NotificationTemplateExpenseCreated, models.NotificationTemplateRecurringExpenseCreated,
		models.NotificationTemplateRecurringExpensePaused, models.NotificationTemplateSettlementPaidYou,
		models.NotificationTemplateSettlementYouPaid, models.NotificationTemplateSettlementConfirmed,
		models.NotificationTemplateSettlementDeclined, models.NotificationTemplateSettlementMemberLeft,
		models.NotificationTemplateMealPlanChanged,
		models.NotificationTemplateMealPlanChangedDigest, models.NotificationTemplateExpensesCreatedDigest,
		models.NotificationTemplateWeeklyDigest, models.NotificationTemplatePinwallReminder,
		models.NotificationTemplateListReminder,
	}
	for _, language := range []string{"en", "de", "es", "fr", "nl"} {
		for _, template := range templates {
			title, body, ok := Render(language, *models.NewNotificationCopy(template, params))
			require.True(t, ok, "%s %s", language, template)
			require.NotEmpty(t, title, "%s %s", language, template)
			require.NotEmpty(t, body, "%s %s", language, template)
			if template != models.NotificationTemplatePinwallReminder {
				require.False(t, strings.ContainsAny(title+body, "{}"), "%s %s: %q %q", language, template, title, body)
			}
		}
	}
}

func TestRenderWritesWhatTheAppShowsInEnglish(t *testing.T) {
	title, body, ok := Render("en", *models.NewNotificationCopy(models.NotificationTemplateSettlementConfirmed,
		map[string]string{"actor_name": "Anna", "amount": "20.00 EUR", "group_name": "Home"}))
	require.True(t, ok)
	require.Equal(t, "Anna confirmed €20.00", title)
	require.NotContains(t, body, "20.00 EUR")

	_, body, ok = Render("de-AT", *models.NewNotificationCopy(models.NotificationTemplatePinwallReminder,
		map[string]string{"content": "Call the plumber {today}"}))
	require.True(t, ok)
	require.Equal(t, "Call the plumber {today}", body, "a note's own text is shown as written")
}
