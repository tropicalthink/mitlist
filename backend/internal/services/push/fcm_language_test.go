package push

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/require"
	"golang.org/x/oauth2"
	"golang.org/x/oauth2/google"

	"github.com/mitlist-app/mitlist/internal/models"
)

// recordingFCM is a direct FCM sender whose FCM records every message it
// receives.
func recordingFCM(t *testing.T) (MobileSender, *[]FCMMessage) {
	t.Helper()
	var received []FCMMessage
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var msg FCMMessage
		if err := json.NewDecoder(r.Body).Decode(&msg); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		received = append(received, msg)
		w.WriteHeader(http.StatusOK)
	}))
	t.Cleanup(server.Close)
	client := &FCMClient{endpoint: server.URL, client: server.Client()}
	client.once.Do(func() {
		client.creds = &google.Credentials{TokenSource: oauth2.StaticTokenSource(&oauth2.Token{AccessToken: "test"})}
	})
	return directFCM{fcm: client}, &received
}

// pushPayload is the notification JSON NotificationService sends: the
// English text, and the copy as a JSON string in data.
func pushPayload(t *testing.T, title, body string, copy *models.NotificationCopy) string {
	t.Helper()
	data := map[string]string{
		"screen":          models.ScreenListDetail,
		"entity_type":     models.EntityTypeList,
		"id":              "11111111-1111-1111-1111-111111111111",
		"notification_id": "22222222-2222-2222-2222-222222222222",
	}
	if copy != nil {
		encoded, err := json.Marshal(copy)
		require.NoError(t, err)
		data["copy"] = string(encoded)
	}
	raw, err := json.Marshal(map[string]any{"title": title, "body": body, "data": data})
	require.NoError(t, err)
	return string(raw)
}

func sendToPhone(t *testing.T, language, payload string) FCMMessage {
	t.Helper()
	sender, received := recordingFCM(t)
	device := models.DeviceToken{Platform: "android", Token: "device-token", Language: language}
	require.NoError(t, sender.SendNotification(context.Background(), device, payload))
	require.Len(t, *received, 1)
	return (*received)[0]
}

// A phone shows the alert block itself while the app is in the background,
// so it must be in the owner's language, worded as the app's inbox words it.
func TestPhonePushAlertIsInTheOwnersLanguage(t *testing.T) {
	itemsAdded := func(count string) *models.NotificationCopy {
		return models.NewNotificationCopy(models.NotificationTemplateListItemsAdded, map[string]string{
			"actor_name": "Anna", "list_name": "Einkauf", "last_item_name": "Eier",
			"group_name": "WG", "item_count": count, "item_names": "Milch, Brot, Eier",
		})
	}
	cases := []struct {
		name        string
		language    string
		copy        *models.NotificationCopy
		title, body string
	}{
		{
			name:     "list reminder in German",
			language: "de",
			copy: models.NewNotificationCopy(models.NotificationTemplateListReminder,
				map[string]string{"list_name": "Wocheneinkauf", "item_count": "3"}),
			title: "Listenerinnerung",
			body:  "Wocheneinkauf · 3 Einträge offen",
		},
		{
			name:     "list reminder with one item left in German",
			language: "de",
			copy: models.NewNotificationCopy(models.NotificationTemplateListReminder,
				map[string]string{"list_name": "Wocheneinkauf", "item_count": "1"}),
			title: "Listenerinnerung",
			body:  "Wocheneinkauf · 1 Eintrag offen",
		},
		{
			name:     "three items added in German",
			language: "de",
			copy:     itemsAdded("3"),
			title:    "Einkauf aktualisiert",
			body:     "Anna hat 3 Einträge zu Einkauf in WG hinzugefügt: Milch, Brot, Eier",
		},
		{
			name:     "one item added in French",
			language: "fr",
			copy:     itemsAdded("1"),
			title:    "Einkauf mise à jour",
			body:     "Anna a ajouté Eier à Einkauf dans WG.",
		},
		{
			name:     "settlement amount written the Dutch way",
			language: "nl",
			copy: models.NewNotificationCopy(models.NotificationTemplateSettlementPaidYou, map[string]string{
				"actor_name": "Anna", "amount": "20.00 EUR", "amount_minor": "2000", "currency": "EUR", "group_name": "WG",
			}),
			title: "Betaling bevestigen",
			body:  "Anna zegt dat die je €\u00a020,00 heeft betaald in WG. Bevestig om de saldi bij te werken.",
		},
		{
			name:     "quiet week in Spanish",
			language: "es",
			copy: models.NewNotificationCopy(models.NotificationTemplateWeeklyDigest,
				map[string]string{"activity_count": "0"}),
			title: "Resumen semanal",
			body:  "No hubo actividad en el hogar esta semana",
		},
		{
			name:     "photo-only pinwall reminder in German",
			language: "de",
			copy:     models.NewNotificationCopy(models.NotificationTemplatePinwallReminder, map[string]string{}),
			title:    "Erinnerung",
			body:     "Fotonotiz",
		},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			payload := pushPayload(t, "English title", "English body", c.copy)

			msg := sendToPhone(t, c.language, payload)

			require.NotNil(t, msg.Message.Notification)
			require.Equal(t, c.title, msg.Message.Notification.Title)
			require.Equal(t, c.body, msg.Message.Notification.Body)
			require.Equal(t, payload, msg.Message.Data["payload"], "the app still gets the payload as sent")
		})
	}
}

// A stored notification's data carries the copy as an object, not a string.
func TestPhonePushAlertReadsCopyStoredAsAnObject(t *testing.T) {
	payload := `{"title":"List reminder","body":"Weekly shop · 3 items left","data":{"entity_type":"list","id":"l1",` +
		`"copy":{"version":1,"template":"list_reminder","params":{"list_name":"Wocheneinkauf","item_count":"3"}}}}`

	msg := sendToPhone(t, "de", payload)

	require.Equal(t, "Listenerinnerung", msg.Message.Notification.Title)
	require.Equal(t, "Wocheneinkauf · 3 Einträge offen", msg.Message.Notification.Body)
}

// Without copy the server can render, the phone shows the text as sent.
func TestPhonePushAlertKeepsTheSentTextWhenItCannotRender(t *testing.T) {
	reminder := models.NewNotificationCopy(models.NotificationTemplateListReminder,
		map[string]string{"list_name": "Weekly shop", "item_count": "3"})
	cases := []struct {
		name     string
		language string
		copy     *models.NotificationCopy
	}{
		{name: "language the app does not have", language: "xx", copy: reminder},
		{name: "language never reported", language: "", copy: reminder},
		{name: "no copy", language: "de"},
		{name: "unknown template", language: "de", copy: models.NewNotificationCopy("something_new", map[string]string{"list_name": "Weekly shop"})},
		{name: "missing param", language: "de", copy: models.NewNotificationCopy(models.NotificationTemplateExpenseCreated,
			map[string]string{"actor_name": "Anna", "group_name": "WG"})},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			payload := pushPayload(t, "List reminder", "Weekly shop · 3 items left", c.copy)

			msg := sendToPhone(t, c.language, payload)

			require.NotNil(t, msg.Message.Notification)
			require.Equal(t, "List reminder", msg.Message.Notification.Title)
			require.Equal(t, "Weekly shop · 3 items left", msg.Message.Notification.Body)
			require.Equal(t, payload, msg.Message.Data["payload"])
		})
	}
}
