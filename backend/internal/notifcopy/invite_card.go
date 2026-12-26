package notifcopy

// InviteCard is what a chat shows for an invite link: the line on top and the
// one under it, in language ("de", "de-AT"; English for one the app does not
// have). inviter is empty when nobody can be named. An invite that no longer
// works, household empty, says so and what to do.
func InviteCard(language, inviter, household string) (title, body, lang string) {
	lang = baseLanguage(language)
	m, known := catalog[lang]
	if !known {
		m, lang = catalog["en"], "en"
	}
	if household == "" {
		return m.welcomeInviteExpiredTitle, m.welcomeInviteExpiredBody, lang
	}
	words := map[string]string{"name": inviter, "household": household}
	title, _ = format(m.inviteLinkTitlePlain, words)
	if inviter != "" {
		title, _ = format(m.inviteLinkTitle, words)
	}
	body, _ = format(m.welcomeInviteJoin, words)
	return title, body, lang
}
