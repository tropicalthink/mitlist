package services

import (
	"net/url"
	"strings"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
)

// notificationEmailWords go round the notification's own two lines in its
// email. They are plain text, which every mail app sets in its own size and
// colours.
type notificationEmailWords struct {
	Open string // before the address the news is about
	Why  string // before the address of the switches
	Must string // in place of Why where no switch holds it (mustReachTypes)
}

var notificationEmailCopies = map[string]notificationEmailWords{
	"en": {
		Open: "Open it in mitlist:",
		Why:  "You get this because emails are switched on in your mitlist notifications. Change that here:",
		Must: "This one comes by email whatever your settings, because it needs an answer from you.",
	},
	"de": {
		Open: "In mitlist öffnen:",
		Why:  "Du bekommst das, weil in deinen mitlist-Benachrichtigungen E-Mails eingeschaltet sind. Ändern kannst du das hier:",
		Must: "Das kommt immer per E-Mail, egal was eingestellt ist, weil es eine Antwort von dir braucht.",
	},
	"es": {
		Open: "Ábrelo en mitlist:",
		Why:  "Recibes esto porque tienes activados los correos en tus notificaciones de mitlist. Puedes cambiarlo aquí:",
		Must: "Este aviso llega por correo sea cual sea tu configuración, porque necesita una respuesta tuya.",
	},
	"fr": {
		Open: "Ouvrir dans mitlist :",
		Why:  "Tu reçois ce message parce que les e-mails sont activés dans tes notifications mitlist. Tu peux changer cela ici :",
		Must: "Ce message arrive par e-mail quels que soient tes réglages, car il attend une réponse de ta part.",
	},
	"nl": {
		Open: "Open het in mitlist:",
		Why:  "Je krijgt dit omdat e-mails aanstaan bij je mitlist-meldingen. Aanpassen kan hier:",
		Must: "Dit komt altijd per e-mail, wat je ook hebt ingesteld, omdat er een antwoord van jou nodig is.",
	},
}

// SetWebApp tells the service where the app is on the web, for the links in
// its emails. Empty (a server without a web app): emails carry no links.
func (s *NotificationService) SetWebApp(origin string) { s.webApp = strings.TrimRight(origin, "/") }

// emailText writes a notification email in the recipient's app language, as
// the push says it: title as subject, then the body, where to open it, and
// how to have no more of them.
func (s *NotificationService) emailText(language, title, body, nType string, payload models.NotificationPayload) (string, string) {
	if payload.Copy != nil {
		if localTitle, localBody, ok := notifcopy.Render(language, *payload.Copy); ok {
			title, body = localTitle, localBody
		}
	}
	words, ok := notificationEmailCopies[language]
	if !ok {
		words = notificationEmailCopies["en"]
	}
	text := body
	if s.webApp != "" {
		text += "\n\n" + words.Open + "\n" + s.webApp + notificationPath(payload)
	}
	switch {
	case mustReachTypes[nType]:
		text += "\n\n" + words.Must
	case s.webApp != "":
		text += "\n\n" + words.Why + "\n" + s.webApp + "/you/notification-preferences"
	}
	return title, text
}

// notificationPath is the page a notification is about, in the web app: the
// one a tap on its push opens (urlForPayload in frontend/web/service_worker.js,
// lib/utils/notification_navigation.dart).
func notificationPath(p models.NotificationPayload) string {
	path, query := "/", url.Values{}
	switch p.Screen {
	case "listDetail":
		path = strings.TrimSuffix("/lists/"+url.PathEscape(p.ID), "/")
	case "choreDetail":
		path = "/chores"
		// One chore opens its turn; several, the tab that says them all.
		if p.ID != "" && (p.Copy == nil || !strings.HasPrefix(p.Copy.Template, models.NotificationTemplateChoresToday)) {
			query.Set("item", p.ID)
		}
	case "expenseDetail":
		path = "/money"
		query.Set("tab", "timeline")
	case "recipeDetail":
		path = strings.TrimSuffix("/recipes/"+url.PathEscape(p.ID), "/")
	case "mealPlan":
		path = "/recipes/meal-plan"
	case "recurringExpenses":
		path = "/money/recurring"
	case "householdHub":
		path = "/home"
		if p.EntityType == "pinwall_post" && p.ID != "" {
			path = "/home/pinwall"
			query.Set("note", p.ID)
		}
	case "settlements":
		path = "/money"
		query.Set("tab", "settlements")
	case "weeklySummary":
		path = "/home"
		if p.GroupID != "" {
			path = "/weekly-summary/" + url.PathEscape(p.GroupID)
		}
	default:
		return path
	}
	if (p.Screen == "expenseDetail" || p.Screen == "settlements") && p.ID != "" {
		query.Set("item", p.ID)
	}
	if p.GroupID != "" {
		query.Set("group", p.GroupID)
	}
	if len(query) == 0 {
		return path
	}
	return path + "?" + query.Encode()
}
