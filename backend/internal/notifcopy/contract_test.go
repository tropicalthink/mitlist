package notifcopy

import (
	"bytes"
	"encoding/json"
	"os"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// contracts/notification-copy/vectors_v1.json holds, for each template, the
// title and body every app language shows. The app's inbox
// (frontend/test/utils/notification_copy_contract_test.dart) and this
// renderer (phone pushes, notification emails) both run it, so a locked phone
// and an email say what the inbox says.
const vectorsPath = "../../../contracts/notification-copy/vectors_v1.json"

type contractFile struct {
	Version int              `json:"version"`
	About   string           `json:"about"`
	Vectors []contractVector `json:"vectors"`
}

type contractVector struct {
	Name     string                  `json:"name"`
	Copy     models.NotificationCopy `json:"copy"`
	Expected map[string]contractText `json:"expected"`
}

type contractText struct {
	Title string `json:"title"`
	Body  string `json:"body"`
}

var contractLanguages = []string{"en", "de", "fr", "es", "nl"}

// TestContractVectors renders every vector in every language. After a wording
// change in the app, UPDATE_NOTIFCOPY_VECTORS=1 rewrites the expected values
// from this renderer; review the diff, and the app's test then checks it.
func TestContractVectors(t *testing.T) {
	raw, err := os.ReadFile(vectorsPath)
	if os.IsNotExist(err) {
		t.Skip("the contract is not in this checkout:", vectorsPath)
	}
	require.NoError(t, err)
	var contract contractFile
	require.NoError(t, json.Unmarshal(raw, &contract))
	require.NotEmpty(t, contract.Vectors)
	update := os.Getenv("UPDATE_NOTIFCOPY_VECTORS") == "1"

	covered := map[string]bool{}
	for i, vector := range contract.Vectors {
		covered[vector.Copy.Template] = true
		for _, language := range contractLanguages {
			title, body, ok := Render(language, vector.Copy)
			if update {
				contract.Vectors[i].Expected[language] = contractText{title, body}
				continue
			}
			require.True(t, ok, "%s in %s did not render", vector.Name, language)
			assert.Equal(t, vector.Expected[language], contractText{title, body}, "%s in %s", vector.Name, language)
		}
	}
	for _, template := range everyTemplate {
		assert.True(t, covered[template], "no contract vector for %s", template)
	}

	if update {
		var out bytes.Buffer
		encoder := json.NewEncoder(&out)
		encoder.SetEscapeHTML(false)
		encoder.SetIndent("", "  ")
		require.NoError(t, encoder.Encode(contract))
		require.NoError(t, os.WriteFile(vectorsPath, out.Bytes(), 0o644))
	}
}

// everyTemplate is every copy template the server sends.
var everyTemplate = []string{
	models.NotificationTemplateChoreDueSoon, models.NotificationTemplateChoreDueToday,
	models.NotificationTemplateChoreOverdue, models.NotificationTemplateChoresToday,
	models.NotificationTemplateAreaToday, models.NotificationTemplateChoresAndAreaToday,
	models.NotificationTemplateListItemsAdded, models.NotificationTemplateExpenseCreated, models.NotificationTemplateRecurringExpenseCreated,
	models.NotificationTemplateRecurringExpensePaused, models.NotificationTemplateSettlementPaidYou,
	models.NotificationTemplateSettlementYouPaid, models.NotificationTemplateSettlementConfirmed,
	models.NotificationTemplateSettlementDeclined, models.NotificationTemplateSettlementMemberLeft,
	models.NotificationTemplateMealPlanChanged, models.NotificationTemplateMealPlanChangedDigest,
	models.NotificationTemplateExpensesCreatedDigest, models.NotificationTemplateWeeklyDigest, models.NotificationTemplateWeeklyWeek,
	models.NotificationTemplatePinwallReminder, models.NotificationTemplateListReminder,
	models.NotificationTemplateStayEndingYou, models.NotificationTemplateStayEndingHousemate,
	models.NotificationTemplateMovedOutAsked,
	models.NotificationTemplateMemberClaimAsked, models.NotificationTemplateMemberClaimYou, models.NotificationTemplateMemberJoined,
}
