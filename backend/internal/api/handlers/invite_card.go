package handlers

import (
	"html/template"
	"net/http"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/mitlist-app/mitlist/internal/api"
)

// inviteCardPage is a page for chats, which read the tags and run no script.
// A person who lands on it all the same has one way on, the app's own page.
var inviteCardPage = template.Must(template.New("card").Parse(`<!DOCTYPE html>
<html lang="{{.Lang}}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>{{.Title}}</title>
<meta name="description" content="{{.Body}}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="mitlist">
<meta property="og:title" content="{{.Title}}">
<meta property="og:description" content="{{.Body}}">
<meta property="og:image" content="{{.Origin}}/icons/Icon-512.png">
<meta property="og:image:width" content="512">
<meta property="og:image:height" content="512">
<meta name="twitter:card" content="summary">
</head>
<body>
<h1>{{.Title}}</h1>
<p>{{.Body}}</p>
<p><a href="{{.Origin}}/welcome?invite={{.Code}}">mitlist</a></p>
</body>
</html>
`))

// InviteCard handles GET /api/v1/invites/{code}/card: what a chat shows for
// an invite link. The web server sends chats' link readers here instead of
// to the app (frontend/nginx/default.conf.template), which they cannot run.
func (h *GroupHandler) InviteCard(w http.ResponseWriter, r *http.Request) {
	code := strings.TrimSpace(chi.URLParam(r, "code"))
	if len(code) < 4 || len(code) > 64 {
		api.RespondError(w, &api.NotFoundError{Resource: "invite"})
		return
	}
	title, body, lang, err := h.service.InviteCard(r.Context(), code, requestLanguage(r))
	if err != nil {
		api.RespondError(w, err)
		return
	}
	scheme := "http"
	if r.TLS != nil || strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https") {
		scheme = "https"
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	_ = inviteCardPage.Execute(w, map[string]string{
		"Title": title, "Body": body, "Lang": lang, "Code": code, "Origin": scheme + "://" + r.Host,
	})
}
