package selfhost

import (
	"context"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// TellOwner mails whoever runs a self-host that something needs them, once
// when it starts and once when it is over. The server page says the same, but
// only to somebody who opens it, and nobody opens it while all seems well.
//
// It does nothing without a status page (the hosted service), without email,
// for email itself, and for what people hardly notice.
func (s *Server) TellOwner(ctx context.Context, o watch.Outage, send func(to, subject, body string, isHTML bool) error) error {
	if !s.cfg.ServerStatus || !s.cfg.EmailConfigured() || !ownersConcern(o.Service) {
		return nil
	}
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer conn.Close(context.Background())
	id, found, err := s.Owner(ctx, conn)
	if err != nil || !found {
		return err
	}
	var email, language string
	if err := conn.QueryRow(ctx, "SELECT email, coalesce(language, '') FROM users WHERE id = $1", id).Scan(&email, &language); err != nil {
		return err
	}
	subject, body := ownerMail(o, language, strings.TrimRight(s.cfg.FrontendURL, "/")+"/you/server")
	return send(email, subject, body, false)
}

func ownersConcern(s watch.Service) bool {
	for _, m := range watch.Mail {
		if s == m {
			return false
		}
	}
	return !s.Minor() && !s.Gate()
}

type ownerWords struct {
	subject, disk, backups, other, page string
	overSubject, over                   string
}

var ownerMails = map[string]ownerWords{
	"en": {
		subject: "Your mitlist server needs a look",
		disk:    "The disk of your mitlist server is almost full. Once it is full, nobody can save anything.",
		backups: "Your mitlist server could not make its last backup, or has made none for days.",
		other:   "Something on your mitlist server has stopped working.",
		page:    "What it is and what to do is here (sign in as the owner):", overSubject: "Your mitlist server is well again",
		over: "What we wrote to you about works again. There is nothing to do.",
	},
	"de": {
		subject: "Dein mitlist-Server braucht dich kurz",
		disk:    "Die Festplatte deines mitlist-Servers ist fast voll. Wenn sie voll ist, kann niemand mehr etwas speichern.",
		backups: "Dein mitlist-Server konnte die letzte Sicherung nicht machen oder hat seit Tagen keine gemacht.",
		other:   "Etwas auf deinem mitlist-Server funktioniert nicht mehr.",
		page:    "Was es ist und was zu tun ist, steht hier (als Besitzer anmelden):", overSubject: "Dein mitlist-Server läuft wieder rund",
		over: "Das, weswegen wir dir geschrieben haben, funktioniert wieder. Du musst nichts tun.",
	},
	"fr": {
		subject: "Votre serveur mitlist a besoin de vous",
		disk:    "Le disque de votre serveur mitlist est presque plein. Une fois plein, plus personne ne peut rien enregistrer.",
		backups: "Votre serveur mitlist n’a pas pu faire sa dernière sauvegarde, ou n’en a pas fait depuis des jours.",
		other:   "Quelque chose ne fonctionne plus sur votre serveur mitlist.",
		page:    "Ce que c’est et quoi faire se trouve ici (connectez-vous comme propriétaire) :", overSubject: "Votre serveur mitlist va de nouveau bien",
		over: "Ce dont nous vous avions parlé fonctionne de nouveau. Il n’y a rien à faire.",
	},
	"es": {
		subject: "Tu servidor de mitlist necesita que le eches un vistazo",
		disk:    "El disco de tu servidor de mitlist está casi lleno. Cuando se llene, nadie podrá guardar nada.",
		backups: "Tu servidor de mitlist no pudo hacer la última copia de seguridad, o no ha hecho ninguna en días.",
		other:   "Algo ha dejado de funcionar en tu servidor de mitlist.",
		page:    "Qué es y qué hacer está aquí (inicia sesión como propietario):", overSubject: "Tu servidor de mitlist vuelve a estar bien",
		over: "Lo que te contamos vuelve a funcionar. No tienes que hacer nada.",
	},
	"nl": {
		subject: "Je mitlist-server heeft je even nodig",
		disk:    "De schijf van je mitlist-server is bijna vol. Als hij vol is, kan niemand meer iets opslaan.",
		backups: "Je mitlist-server kon de laatste back-up niet maken, of heeft er al dagen geen gemaakt.",
		other:   "Er werkt iets niet meer op je mitlist-server.",
		page:    "Wat het is en wat je kunt doen, staat hier (log in als eigenaar):", overSubject: "Je mitlist-server doet het weer",
		over: "Waar we je over schreven, werkt weer. Je hoeft niets te doen.",
	},
}

func ownerMail(o watch.Outage, language, page string) (subject, body string) {
	base, _, _ := strings.Cut(strings.ToLower(strings.ReplaceAll(language, "_", "-")), "-")
	w, ok := ownerMails[base]
	if !ok {
		w = ownerMails["en"]
	}
	if o.ClosedAt != nil {
		return w.overSubject, w.over + "\n\n" + page + "\n"
	}
	what := w.other
	switch o.Service {
	case watch.Disk:
		what = w.disk
	case watch.Backups:
		what = w.backups
	}
	return w.subject, what + "\n\n" + w.page + "\n" + page + "\n\n./mitlist doctor\n"
}
