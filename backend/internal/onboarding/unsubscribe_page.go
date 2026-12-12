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
}

// WritesIn reports whether the emails are written in language, so a link
// that names it opens a page in it.
func WritesIn(language string) bool {
	_, ok := chromeCopies[language]
	return ok
}

// UnsubscribePageCopy is the unsubscribe page in language, English when the
// emails are not written in it. The tab names match the app's (You, Du, Tú,
// Toi, Jij).
func UnsubscribePageCopy(language string) UnsubscribePage {
	lang := languageFor(language)
	page := unsubscribePages[lang]
	page.Lang = lang
	return page
}

var unsubscribePages = map[string]UnsubscribePage{
	"en": {
		DoneTitle:    "You're unsubscribed",
		DoneBody:     "No more tips from mitlist. Account emails, like a password reset you ask for, still arrive. Changed your mind? Turn tips back on in the app under You.",
		BadLinkTitle: "That link did not work",
		BadLinkBody:  "The unsubscribe link is incomplete or has been altered. Open the email again and use the link at the bottom, or turn tips off in the app under You.",
		FailedTitle:  "Something went wrong",
		FailedBody:   "That was on our side. Open the link again in a minute.",
		OpenApp:      "Open mitlist",
	},
	"de": {
		DoneTitle:    "Du bist abgemeldet",
		DoneBody:     "Keine Tipps mehr von mitlist. Konto-E-Mails, etwa ein Passwort-Reset, den du anforderst, kommen weiterhin an. Anders überlegt? Schalte die Tipps in der App unter „Du“ wieder ein.",
		BadLinkTitle: "Dieser Link hat nicht funktioniert",
		BadLinkBody:  "Der Abmeldelink ist unvollständig oder wurde verändert. Öffne die E-Mail noch einmal und nutze den Link ganz unten, oder schalte die Tipps in der App unter „Du“ aus.",
		FailedTitle:  "Etwas ist schiefgelaufen",
		FailedBody:   "Das lag an uns. Öffne den Link in einer Minute noch einmal.",
		OpenApp:      "mitlist öffnen",
	},
	"es": {
		DoneTitle:    "Te has dado de baja",
		DoneBody:     "No recibirás más consejos de mitlist. Los correos de la cuenta, como el de restablecer la contraseña que pidas, seguirán llegando. ¿Has cambiado de idea? Vuelve a activar los consejos en la app, en «Tú».",
		BadLinkTitle: "Ese enlace no ha funcionado",
		BadLinkBody:  "El enlace para darte de baja está incompleto o se ha modificado. Abre el correo de nuevo y usa el enlace del final, o desactiva los consejos en la app, en «Tú».",
		FailedTitle:  "Algo ha salido mal",
		FailedBody:   "Ha sido cosa nuestra. Vuelve a abrir el enlace dentro de un minuto.",
		OpenApp:      "Abrir mitlist",
	},
	"fr": {
		DoneTitle:    "Désabonnement confirmé",
		DoneBody:     "Plus de conseils de mitlist. Les e-mails liés au compte, comme une réinitialisation de mot de passe que tu demandes, arrivent toujours. Tu as changé d'avis ? Réactive les conseils dans l'app, sous « Toi ».",
		BadLinkTitle: "Ce lien n'a pas fonctionné",
		BadLinkBody:  "Le lien de désabonnement est incomplet ou a été modifié. Ouvre de nouveau l'e-mail et utilise le lien tout en bas, ou désactive les conseils dans l'app, sous « Toi ».",
		FailedTitle:  "Un problème est survenu",
		FailedBody:   "Le souci vient de chez nous. Rouvre le lien dans une minute.",
		OpenApp:      "Ouvrir mitlist",
	},
	"nl": {
		DoneTitle:    "Je bent afgemeld",
		DoneBody:     "Geen tips meer van mitlist. Account-e-mails, zoals een wachtwoordreset die je aanvraagt, komen gewoon aan. Toch van gedachten veranderd? Zet de tips in de app weer aan onder Jij.",
		BadLinkTitle: "Die link werkte niet",
		BadLinkBody:  "De afmeldlink is onvolledig of aangepast. Open de e-mail opnieuw en gebruik de link onderaan, of zet de tips in de app uit onder Jij.",
		FailedTitle:  "Er ging iets mis",
		FailedBody:   "Dat lag aan ons. Open de link over een minuut opnieuw.",
		OpenApp:      "mitlist openen",
	},
}
