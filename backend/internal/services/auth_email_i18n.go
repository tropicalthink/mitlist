package services

import "strings"

// The account emails (sign-up verification, password reset) in each of the
// app's languages (validation.SupportedLanguages), with the app's form of
// address (du, tu, tú, je). They are kept here rather than in the app's ARB
// files because the app never shows them, as internal/onboarding keeps its
// emails. A language without words here gets English.

// authEmailWords is one language's words for both account emails.
type authEmailWords struct {
	Lang string
	// LinkHint leads into the bare link under the button.
	LinkHint string
	// Expiry is a format string for the code's lifetime in minutes.
	Expiry  string
	Tagline string
	Verify  codeEmailWords
	Reset   codeEmailWords
	// Late opens a mail that could not go out when it was asked for.
	Late string
}

// codeEmailWords is one email's words. Preheader is a format string for the
// code; TextCode ends just before it, on the "code is:" line text-only
// clients (and the English tests) read.
type codeEmailWords struct {
	Subject         string
	Preheader       string
	Eyebrow         string
	Heading         string
	Intro           string
	CodeLabel       string
	ButtonLabel     string
	Unrequested     string
	TextCode        string
	TextLink        string
	TextUnrequested string
}

// authEmailWordsFor resolves a language ("de", "de-AT", "") to its words.
func authEmailWordsFor(language string) authEmailWords {
	language = strings.ToLower(strings.TrimSpace(language))
	if i := strings.IndexAny(language, "-_"); i >= 0 {
		language = language[:i]
	}
	if words, ok := authEmailCopies[language]; ok {
		return words
	}
	return authEmailCopies["en"]
}

var authEmailCopies = map[string]authEmailWords{
	"en": {
		Lang:     "en",
		Late:     "You asked for this earlier and we couldn't send it until now. Sorry for the wait.",
		LinkHint: "Button not working? Paste this link into your browser:",
		Expiry:   "The code expires in %d minutes.",
		Tagline:  "the shared household desk: lists, money, chores, recipes.",
		Verify: codeEmailWords{
			Subject:         "Verify your mitlist account",
			Preheader:       "Your mitlist verification code is %s",
			Eyebrow:         "New account",
			Heading:         "One tap and you're in",
			Intro:           "Confirm this is your address and your mitlist account is ready. Open the app with the button, or type the code into the sign-up screen.",
			CodeLabel:       "Your code",
			ButtonLabel:     "Verify in mitlist",
			Unrequested:     "Didn't create a mitlist account? Ignore this email and nothing happens.",
			TextCode:        "Your email verification code is: ",
			TextLink:        "Or open this link to verify in one tap:",
			TextUnrequested: "If you did not create a mitlist account, ignore this email.",
		},
		Reset: codeEmailWords{
			Subject:         "Reset your mitlist password",
			Preheader:       "Your mitlist password reset code is %s",
			Eyebrow:         "Password reset",
			Heading:         "Let's get you back in",
			Intro:           "Someone asked to reset the password for this mitlist account. Open the app with the button to choose a new one, or type the code into the reset form.",
			CodeLabel:       "Reset code",
			ButtonLabel:     "Reset password in mitlist",
			Unrequested:     "Didn't ask for this? Ignore this email; your password stays as it is.",
			TextCode:        "Your password reset code is: ",
			TextLink:        "Or open this link to choose a new password:",
			TextUnrequested: "If you did not ask to reset your password, ignore this email; your password stays as it is.",
		},
	},
	"de": {
		Lang:     "de",
		Late:     "Du hast das vor einer Weile angefordert, und wir konnten es erst jetzt schicken. Entschuldige die Wartezeit.",
		LinkHint: "Der Button funktioniert nicht? Füge diesen Link in deinen Browser ein:",
		Expiry:   "Der Code läuft in %d Minuten ab.",
		Tagline:  "der gemeinsame Haushalts-Schreibtisch: Listen, Geld, Aufgaben, Rezepte.",
		Verify: codeEmailWords{
			Subject:         "Bestätige dein mitlist-Konto",
			Preheader:       "Dein mitlist-Bestätigungscode lautet %s",
			Eyebrow:         "Neues Konto",
			Heading:         "Ein Tipp und du bist drin",
			Intro:           "Bestätige, dass das deine Adresse ist, dann ist dein mitlist-Konto bereit. Öffne die App mit dem Button oder gib den Code bei der Registrierung ein.",
			CodeLabel:       "Dein Code",
			ButtonLabel:     "In mitlist bestätigen",
			Unrequested:     "Du hast kein mitlist-Konto angelegt? Ignoriere diese E-Mail, dann passiert nichts.",
			TextCode:        "Dein E-Mail-Bestätigungscode lautet: ",
			TextLink:        "Oder öffne diesen Link, um mit einem Tipp zu bestätigen:",
			TextUnrequested: "Wenn du kein mitlist-Konto angelegt hast, ignoriere diese E-Mail.",
		},
		Reset: codeEmailWords{
			Subject:         "Setze dein mitlist-Passwort zurück",
			Preheader:       "Dein mitlist-Code zum Zurücksetzen des Passworts lautet %s",
			Eyebrow:         "Passwort zurücksetzen",
			Heading:         "So kommst du wieder rein",
			Intro:           "Jemand möchte das Passwort für dieses mitlist-Konto zurücksetzen. Öffne die App mit dem Button, um ein neues zu wählen, oder gib den Code im Formular zum Zurücksetzen ein.",
			CodeLabel:       "Code zum Zurücksetzen",
			ButtonLabel:     "Passwort in mitlist zurücksetzen",
			Unrequested:     "Das warst nicht du? Ignoriere diese E-Mail; dein Passwort bleibt, wie es ist.",
			TextCode:        "Dein Code zum Zurücksetzen des Passworts lautet: ",
			TextLink:        "Oder öffne diesen Link, um ein neues Passwort zu wählen:",
			TextUnrequested: "Wenn du das Zurücksetzen nicht angefordert hast, ignoriere diese E-Mail; dein Passwort bleibt, wie es ist.",
		},
	},
	"es": {
		Lang:     "es",
		Late:     "Lo pediste hace un rato y no hemos podido enviártelo hasta ahora. Perdona la espera.",
		LinkHint: "¿El botón no funciona? Pega este enlace en tu navegador:",
		Expiry:   "El código caduca en %d minutos.",
		Tagline:  "el escritorio compartido del hogar: listas, dinero, tareas, recetas.",
		Verify: codeEmailWords{
			Subject:         "Verifica tu cuenta de mitlist",
			Preheader:       "Tu código de verificación de mitlist es %s",
			Eyebrow:         "Cuenta nueva",
			Heading:         "Un toque y listo",
			Intro:           "Confirma que esta es tu dirección y tu cuenta de mitlist estará lista. Abre la app con el botón o escribe el código en la pantalla de registro.",
			CodeLabel:       "Tu código",
			ButtonLabel:     "Verificar en mitlist",
			Unrequested:     "¿No creaste una cuenta de mitlist? Ignora este correo y no pasará nada.",
			TextCode:        "Tu código de verificación de correo es: ",
			TextLink:        "O abre este enlace para verificar con un toque:",
			TextUnrequested: "Si no creaste una cuenta de mitlist, ignora este correo.",
		},
		Reset: codeEmailWords{
			Subject:         "Restablece tu contraseña de mitlist",
			Preheader:       "Tu código para restablecer la contraseña de mitlist es %s",
			Eyebrow:         "Restablecer contraseña",
			Heading:         "Vamos a recuperar tu acceso",
			Intro:           "Alguien pidió restablecer la contraseña de esta cuenta de mitlist. Abre la app con el botón para elegir una nueva o escribe el código en el formulario de restablecimiento.",
			CodeLabel:       "Código de restablecimiento",
			ButtonLabel:     "Restablecer en mitlist",
			Unrequested:     "¿No lo pediste tú? Ignora este correo; tu contraseña sigue igual.",
			TextCode:        "Tu código para restablecer la contraseña es: ",
			TextLink:        "O abre este enlace para elegir una contraseña nueva:",
			TextUnrequested: "Si no pediste restablecer tu contraseña, ignora este correo; tu contraseña sigue igual.",
		},
	},
	"fr": {
		Lang:     "fr",
		Late:     "Tu l’as demandé il y a un moment et nous n’avons pas pu te l’envoyer avant. Désolés pour l’attente.",
		LinkHint: "Le bouton ne marche pas ? Colle ce lien dans ton navigateur :",
		Expiry:   "Le code expire dans %d minutes.",
		Tagline:  "le bureau partagé du foyer : listes, argent, tâches, recettes.",
		Verify: codeEmailWords{
			Subject:         "Confirme ton compte mitlist",
			Preheader:       "Ton code de vérification mitlist est %s",
			Eyebrow:         "Nouveau compte",
			Heading:         "Un geste et c'est parti",
			Intro:           "Confirme que cette adresse est bien la tienne et ton compte mitlist est prêt. Ouvre l'app avec le bouton, ou saisis le code sur l'écran d'inscription.",
			CodeLabel:       "Ton code",
			ButtonLabel:     "Confirmer dans mitlist",
			Unrequested:     "Tu n'as pas créé de compte mitlist ? Ignore cet e-mail, il ne se passera rien.",
			TextCode:        "Ton code de vérification d'e-mail est : ",
			TextLink:        "Ou ouvre ce lien pour confirmer en un geste :",
			TextUnrequested: "Si tu n'as pas créé de compte mitlist, ignore cet e-mail.",
		},
		Reset: codeEmailWords{
			Subject:         "Réinitialise ton mot de passe mitlist",
			Preheader:       "Ton code de réinitialisation mitlist est %s",
			Eyebrow:         "Mot de passe oublié",
			Heading:         "Retrouve l'accès à ton compte",
			Intro:           "Quelqu'un a demandé à réinitialiser le mot de passe de ce compte mitlist. Ouvre l'app avec le bouton pour en choisir un nouveau, ou saisis le code dans le formulaire de réinitialisation.",
			CodeLabel:       "Code de réinitialisation",
			ButtonLabel:     "Réinitialiser dans mitlist",
			Unrequested:     "Ce n'était pas toi ? Ignore cet e-mail ; ton mot de passe reste inchangé.",
			TextCode:        "Ton code de réinitialisation du mot de passe est : ",
			TextLink:        "Ou ouvre ce lien pour choisir un nouveau mot de passe :",
			TextUnrequested: "Si tu n'as pas demandé à réinitialiser ton mot de passe, ignore cet e-mail ; ton mot de passe reste inchangé.",
		},
	},
	"nl": {
		Lang:     "nl",
		Late:     "Je vroeg hier eerder om, maar we konden het nu pas sturen. Sorry voor het wachten.",
		LinkHint: "Werkt de knop niet? Plak deze link in je browser:",
		Expiry:   "De code verloopt over %d minuten.",
		Tagline:  "het gedeelde huishoudbureau: lijsten, geld, klusjes, recepten.",
		Verify: codeEmailWords{
			Subject:         "Bevestig je mitlist-account",
			Preheader:       "Je mitlist-verificatiecode is %s",
			Eyebrow:         "Nieuw account",
			Heading:         "Eén tik en je bent binnen",
			Intro:           "Bevestig dat dit jouw adres is en je mitlist-account is klaar. Open de app met de knop, of typ de code in het aanmeldscherm.",
			CodeLabel:       "Je code",
			ButtonLabel:     "Bevestigen in mitlist",
			Unrequested:     "Geen mitlist-account aangemaakt? Negeer deze e-mail, dan gebeurt er niets.",
			TextCode:        "Je e-mailverificatiecode is: ",
			TextLink:        "Of open deze link om met één tik te bevestigen:",
			TextUnrequested: "Heb je geen mitlist-account aangemaakt, negeer dan deze e-mail.",
		},
		Reset: codeEmailWords{
			Subject:         "Stel je mitlist-wachtwoord opnieuw in",
			Preheader:       "Je mitlist-code om je wachtwoord opnieuw in te stellen is %s",
			Eyebrow:         "Wachtwoord herstellen",
			Heading:         "Zo kom je weer binnen",
			Intro:           "Iemand heeft gevraagd het wachtwoord van dit mitlist-account opnieuw in te stellen. Open de app met de knop om een nieuw wachtwoord te kiezen, of typ de code in het herstelformulier.",
			CodeLabel:       "Herstelcode",
			ButtonLabel:     "Wachtwoord herstellen in mitlist",
			Unrequested:     "Niet aangevraagd? Negeer deze e-mail; je wachtwoord blijft zoals het is.",
			TextCode:        "Je code om je wachtwoord opnieuw in te stellen is: ",
			TextLink:        "Of open deze link om een nieuw wachtwoord te kiezen:",
			TextUnrequested: "Heb je niet gevraagd je wachtwoord opnieuw in te stellen, negeer dan deze e-mail; je wachtwoord blijft zoals het is.",
		},
	},
}

// emailLanguage is the language an account email is written in: the one the
// account's app last reported, else the one the request asked for (a new
// sign-up, or a guest, whose app never reports one).
func emailLanguage(stored *string, requested string) string {
	if stored != nil && *stored != "" {
		return *stored
	}
	return requested
}
