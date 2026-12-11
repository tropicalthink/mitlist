package handlers

import (
	"context"
	"html/template"
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/onboarding"
)

// tipsOptOutStore is the one write the unsubscribe link performs, and the
// read that finds the account's language for the page.
type tipsOptOutStore interface {
	SetTipsEmailsEnabled(ctx context.Context, userID uuid.UUID, enabled bool) error
	GetByID(ctx context.Context, id uuid.UUID) (*models.User, error)
}

// EmailUnsubscribeHandler serves the link in the onboarding emails' footer
// and List-Unsubscribe header. It is public: the HMAC token in the query is
// the credential, since the person clicking is in their mail client, not
// signed in to the app.
type EmailUnsubscribeHandler struct {
	cfg   *config.Config
	store tipsOptOutStore
}

func NewEmailUnsubscribeHandler(cfg *config.Config, store tipsOptOutStore) *EmailUnsubscribeHandler {
	return &EmailUnsubscribeHandler{cfg: cfg, store: store}
}

// RegisterRoutes mounts the endpoint. GET is the footer link a person clicks;
// POST is RFC 8058 one-click, which Gmail and the like send without showing
// the person a page. Both do the same thing.
func (h *EmailUnsubscribeHandler) RegisterRoutes(r chi.Router) {
	r.Get("/email/unsubscribe", h.Unsubscribe)
	r.Post("/email/unsubscribe", h.Unsubscribe)
	r.Get("/email/assets/{filename}", h.Hero)
}

// Hero serves a campaign's embedded static illustration. It contains no recipient
// identifier or tracking parameter and is safe for public, long-lived caches.
func (h *EmailUnsubscribeHandler) Hero(w http.ResponseWriter, r *http.Request) {
	data, ok := onboarding.HeroImage(chi.URLParam(r, "filename"))
	if !ok {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

// Unsubscribe turns the tips series off for the account named by the token.
// It answers 200 with the same page for a valid token and for one that names
// a since-deleted account, and 400 only for a token that fails the MAC; there
// is nothing to enumerate either way, since a token cannot be guessed.
func (h *EmailUnsubscribeHandler) Unsubscribe(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	language := pageLanguage(nil, r)
	if !middleware.CheckLimit("email-unsubscribe:"+middleware.ExtractIP(r), 20, 20.0/600) {
		w.Header().Set("Retry-After", "60")
		http.Error(w, unsubscribeWording[language].Busy, http.StatusTooManyRequests)
		return
	}
	userID, ok := onboarding.ParseUnsubscribeToken([]byte(h.cfg.SecretKey), r.URL.Query().Get("token"))
	if !ok {
		words := unsubscribeWording[language]
		h.render(w, http.StatusBadRequest, language, words.BrokenTitle, words.BrokenBody)
		return
	}
	if user, err := h.store.GetByID(r.Context(), userID); err == nil {
		language = pageLanguage(user.Language, r)
	}
	words := unsubscribeWording[language]
	if err := h.store.SetTipsEmailsEnabled(r.Context(), userID, false); err != nil {
		http.Error(w, words.Failed, http.StatusInternalServerError)
		return
	}
	h.render(w, http.StatusOK, language, words.DoneTitle, words.DoneBody)
}

type unsubscribePage struct {
	Language string
	Title    string
	Body     string
	Open     string
	App      string
}

// unsubscribeWords is the page in one language. It names the app's own
// setting and tab ("Tips by email" under You) as the app's translations do.
type unsubscribeWords struct {
	BrokenTitle, BrokenBody, DoneTitle, DoneBody, Open, Busy, Failed string
}

// unsubscribeWording covers validation.SupportedLanguages, every language
// requestLanguage answers with.
var unsubscribeWording = map[string]unsubscribeWords{
	"en": {
		BrokenTitle: "That link did not work",
		BrokenBody:  "The unsubscribe link is incomplete or has been altered. Open the email again and use the link at the bottom, or turn tips off in the app under You.",
		DoneTitle:   "You're unsubscribed",
		DoneBody:    "No more tips from mitlist. Account emails, like a password reset you ask for, still arrive. Changed your mind? Turn tips back on in the app under You.",
		Open:        "Open mitlist",
		Busy:        "Please wait a moment and try again.",
		Failed:      "Something went wrong on our side. Please try again in a minute.",
	},
	"de": {
		BrokenTitle: "Dieser Link hat nicht funktioniert",
		BrokenBody:  "Der Abmeldelink ist unvollständig oder wurde verändert. Öffne die E-Mail noch einmal und nimm den Link ganz unten, oder schalte „Tipps per E-Mail“ in der App unter „Du“ aus.",
		DoneTitle:   "Du bist abgemeldet",
		DoneBody:    "Keine Tipps mehr von mitlist. Konto-E-Mails, etwa wenn du dein Passwort zurücksetzt, kommen weiterhin an. Doch wieder Lust darauf? Schalte „Tipps per E-Mail“ in der App unter „Du“ wieder ein.",
		Open:        "mitlist öffnen",
		Busy:        "Warte kurz und versuch es dann noch einmal.",
		Failed:      "Bei uns ist etwas schiefgelaufen. Versuch es in einer Minute noch einmal.",
	},
	"fr": {
		BrokenTitle: "Ce lien n'a pas marché",
		BrokenBody:  "Le lien de désabonnement est incomplet ou a été modifié. Rouvre l'e-mail et utilise le lien tout en bas, ou désactive «\u00a0Conseils par e-mail\u00a0» dans l'appli, sous «\u00a0Toi\u00a0».",
		DoneTitle:   "Plus de conseils par e-mail",
		DoneBody:    "Tu ne recevras plus de conseils de mitlist. Les e-mails liés à ton compte, comme une réinitialisation de mot de passe que tu demandes, arrivent toujours. Tu as changé d'avis\u00a0? Réactive «\u00a0Conseils par e-mail\u00a0» dans l'appli, sous «\u00a0Toi\u00a0».",
		Open:        "Ouvrir mitlist",
		Busy:        "Patiente un instant, puis réessaie.",
		Failed:      "Un souci de notre côté. Réessaie dans une minute.",
	},
	"es": {
		BrokenTitle: "Este enlace no ha funcionado",
		BrokenBody:  "El enlace para darte de baja está incompleto o se ha modificado. Vuelve a abrir el correo y usa el enlace del final, o desactiva «Consejos por correo» en la app, en «Tú».",
		DoneTitle:   "Te has dado de baja",
		DoneBody:    "Ya no recibirás consejos de mitlist. Los correos de la cuenta, como el de restablecer la contraseña cuando lo pidas, siguen llegando. ¿Has cambiado de idea? Vuelve a activar «Consejos por correo» en la app, en «Tú».",
		Open:        "Abrir mitlist",
		Busy:        "Espera un momento y vuelve a intentarlo.",
		Failed:      "Algo ha fallado por nuestra parte. Vuelve a intentarlo en un minuto.",
	},
	"nl": {
		BrokenTitle: "Deze link werkte niet",
		BrokenBody:  "De afmeldlink is onvolledig of aangepast. Open de e-mail opnieuw en gebruik de link onderaan, of zet ‘Tips per e-mail’ uit in de app onder ‘Jij’.",
		DoneTitle:   "Je bent afgemeld",
		DoneBody:    "Geen tips meer van mitlist. Account-e-mails, zoals een wachtwoordreset die je zelf aanvraagt, komen gewoon aan. Toch weer tips? Zet ‘Tips per e-mail’ weer aan in de app onder ‘Jij’.",
		Open:        "mitlist openen",
		Busy:        "Wacht even en probeer het opnieuw.",
		Failed:      "Er ging bij ons iets mis. Probeer het over een minuut opnieuw.",
	},
}

// pageLanguage is the account's stored language when it has one the page is
// written in, else the one the browser asks for, else English.
func pageLanguage(stored *string, r *http.Request) string {
	if stored != nil {
		if _, ok := unsubscribeWording[*stored]; ok {
			return *stored
		}
	}
	if language := requestLanguage(r); language != "" {
		return language
	}
	return "en"
}

func (h *EmailUnsubscribeHandler) render(w http.ResponseWriter, status int, language, title, body string) {
	page := unsubscribePage{Language: language, Title: title, Body: body, Open: unsubscribeWording[language].Open, App: h.cfg.FrontendURL}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(status)
	_ = unsubscribeTemplate.Execute(w, page)
}

// The page borrows the emails' desk so the click lands somewhere that looks
// like where it came from.
var unsubscribeTemplate = template.Must(template.New("unsubscribe").Parse(`<!DOCTYPE html>
<html lang="{{.Language}}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>{{.Title}} · mitlist</title>
<style>
  body { margin:0; background:#f7f4ec; font-family:'Space Grotesk',Helvetica,Arial,sans-serif; color:#1a1714; }
  .wrap { max-width:560px; margin:0 auto; padding:48px 16px; }
  .mark { display:flex; align-items:center; gap:10px; font-weight:700; font-size:24px; letter-spacing:-0.03em; margin-bottom:18px; }
  .mark i { width:14px; height:14px; background:#f97316; border:2px solid #1a1714; display:inline-block; }
  .card { background:#fffcf7; border:2px solid #1a1714; box-shadow:7px 7px 0 #1a1714; padding:34px 36px 30px; }
  h1 { margin:0 0 12px; font-size:32px; line-height:36px; letter-spacing:-0.03em; }
  p { margin:0; font-size:16px; line-height:24px; color:#453d36; }
  a.btn { display:inline-block; margin-top:26px; background:#f97316; border:2px solid #1a1714; box-shadow:5px 5px 0 #1a1714; padding:12px 22px; font-weight:700; color:#1a1714; text-decoration:none; }
</style>
</head>
<body>
<div class="wrap">
  <div class="mark"><i></i>mitlist</div>
  <div class="card">
    <h1>{{.Title}}</h1>
    <p>{{.Body}}</p>
    {{if .App}}<a class="btn" href="{{.App}}">{{.Open}} &rarr;</a>{{end}}
  </div>
</div>
</body>
</html>
`))
