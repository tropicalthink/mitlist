package onboarding

// UnsubscribePage is the copy of the page the unsubscribe link opens, in the
// language of the email the link came from.
type UnsubscribePage struct {
	// Lang is the page's language tag, one the emails are written in.
	Lang string
	// Done: tips are off. BadLink: the token failed its check. Failed: the
	// opt-out could not be saved.
	DoneTitle    string
	DoneBody     string
	BadLinkTitle string
	BadLinkBody  string
	FailedTitle  string
	FailedBody   string
	// OpenApp labels the button back to the app.
	OpenApp string
	// Busy answers a reader who opened the link too often in a row.
	Busy string
}

// WritesIn reports whether the emails are written in language, so a link
// that names it opens a page in it.
func WritesIn(language string) bool {
	_, ok := chromeCopies[language]
	return ok
}

// UnsubscribePageCopy is the unsubscribe page in language, English when the
// emails are not written in it. It names the app's own setting and tab
// ("Tips by email" under You) as the app's translations do.
func UnsubscribePageCopy(language string) UnsubscribePage {
	lang := languageFor(language)
	page := unsubscribePages[lang]
	page.Lang = lang
	return page
}

var unsubscribePages = map[string]UnsubscribePage{
	"en": {
		BadLinkTitle: "That link did not work",
		BadLinkBody:  "The unsubscribe link is incomplete or has been altered. Open the email again and use the link at the bottom, or turn tips off in the app under You.",
		DoneTitle:    "You're unsubscribed",
		DoneBody:     "No more tips from mitlist. Account emails, like a password reset you ask for, still arrive. Changed your mind? Turn tips back on in the app under You.",
		OpenApp:      "Open mitlist",
		Busy:         "Please wait a moment and try again.",
		FailedTitle:  "Something went wrong",
		FailedBody:   "That was on our side. Open the link again in a minute.",
	},
	"de": {
		BadLinkTitle: "Dieser Link hat nicht funktioniert",
		BadLinkBody:  "Der Abmeldelink ist unvollständig oder wurde verändert. Öffne die E-Mail noch einmal und nimm den Link ganz unten, oder schalte „Tipps per E-Mail“ in der App unter „Du“ aus.",
		DoneTitle:    "Du bist abgemeldet",
		DoneBody:     "Keine Tipps mehr von mitlist. Konto-E-Mails, etwa wenn du dein Passwort zurücksetzt, kommen weiterhin an. Doch wieder Lust darauf? Schalte „Tipps per E-Mail“ in der App unter „Du“ wieder ein.",
		OpenApp:      "mitlist öffnen",
		Busy:         "Warte kurz und versuch es dann noch einmal.",
		FailedTitle:  "Etwas ist schiefgelaufen",
		FailedBody:   "Das lag an uns. Öffne den Link in einer Minute noch einmal.",
	},
	"fr": {
		BadLinkTitle: "Ce lien n'a pas marché",
		BadLinkBody:  "Le lien de désabonnement est incomplet ou a été modifié. Rouvre l'e-mail et utilise le lien tout en bas, ou désactive «\u00a0Conseils par e-mail\u00a0» dans l'appli, sous «\u00a0Toi\u00a0».",
		DoneTitle:    "Plus de conseils par e-mail",
		DoneBody:     "Tu ne recevras plus de conseils de mitlist. Les e-mails liés à ton compte, comme une réinitialisation de mot de passe que tu demandes, arrivent toujours. Tu as changé d'avis\u00a0? Réactive «\u00a0Conseils par e-mail\u00a0» dans l'appli, sous «\u00a0Toi\u00a0».",
		OpenApp:      "Ouvrir mitlist",
		Busy:         "Patiente un instant, puis réessaie.",
		FailedTitle:  "Un problème est survenu",
		FailedBody:   "Le souci vient de chez nous. Rouvre le lien dans une minute.",
	},
	"es": {
		BadLinkTitle: "Este enlace no ha funcionado",
		BadLinkBody:  "El enlace para darte de baja está incompleto o se ha modificado. Vuelve a abrir el correo y usa el enlace del final, o desactiva «Consejos por correo» en la app, en «Tú».",
		DoneTitle:    "Te has dado de baja",
		DoneBody:     "Ya no recibirás consejos de mitlist. Los correos de la cuenta, como el de restablecer la contraseña cuando lo pidas, siguen llegando. ¿Has cambiado de idea? Vuelve a activar «Consejos por correo» en la app, en «Tú».",
		OpenApp:      "Abrir mitlist",
		Busy:         "Espera un momento y vuelve a intentarlo.",
		FailedTitle:  "Algo ha salido mal",
		FailedBody:   "Ha sido cosa nuestra. Vuelve a abrir el enlace dentro de un minuto.",
	},
	"nl": {
		BadLinkTitle: "Deze link werkte niet",
		BadLinkBody:  "De afmeldlink is onvolledig of aangepast. Open de e-mail opnieuw en gebruik de link onderaan, of zet ‘Tips per e-mail’ uit in de app onder ‘Jij’.",
		DoneTitle:    "Je bent afgemeld",
		DoneBody:     "Geen tips meer van mitlist. Account-e-mails, zoals een wachtwoordreset die je zelf aanvraagt, komen gewoon aan. Toch weer tips? Zet ‘Tips per e-mail’ weer aan in de app onder ‘Jij’.",
		OpenApp:      "mitlist openen",
		Busy:         "Wacht even en probeer het opnieuw.",
		FailedTitle:  "Er ging iets mis",
		FailedBody:   "Dat lag aan ons. Open de link over een minuut opnieuw.",
	},
}
