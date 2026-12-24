package mail

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"mime/multipart"
	"net/textproto"
	"strings"
	"time"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Service sends emails through Amazon SES when it is configured, falling back
// to SMTP otherwise: the generic SMTP_HOST server first, then SendGrid and
// Brevo.
type Service struct {
	cfg *config.Config
	log *logger.Logger

	sesState sesState

	// smtpSend delivers one message to one SMTP provider. Nil means the real
	// network path, sendViaSMTP; tests swap it to observe provider order.
	smtpSend func(p smtpProvider, from string, to []string, msg []byte) error

	// board hears how every send went.
	board *watch.Board
}

// New creates a new mail service.
func New(cfg *config.Config, log *logger.Logger) *Service {
	return &Service{cfg: cfg, log: log, board: watch.Here()}
}

// WatchOn makes the service tell another board than the process's own.
func (s *Service) WatchOn(b *watch.Board) { s.board = b }

// Down reports whether no provider set up here can send anything now.
func (s *Service) Down() bool { return s.board.AllDown(watch.Mail...) }

// Watch puts every provider set up here on the board, with a check that
// sends nothing: SES is asked about our account, an SMTP server signed in to.
func (s *Service) Watch() {
	if s.sesEnabled() {
		s.board.InUse(watch.MailSES, watch.Every(10*time.Minute), s.checkSES)
	}
	for _, p := range s.smtpProviders() {
		if p.configured() {
			s.board.InUse(p.service(), watch.Every(time.Hour), func(context.Context) error { return checkSMTPProvider(p) })
		}
	}
}

// sanitizeHeader removes CR and LF characters from a header value to prevent
// header injection. Any \r or \n in a field like To/Subject/From would allow an
// attacker to inject arbitrary headers or body content.
func sanitizeHeader(s string) string {
	s = strings.ReplaceAll(s, "\r", "")
	s = strings.ReplaceAll(s, "\n", "")
	return s
}

// buildMessage assembles a well-formed RFC 2822 email message as a byte slice.
// All header values are sanitized to strip CR/LF before being written. This is
// a pure function that can be tested without an SMTP connection.
func buildMessage(from, to, subject, body string, isHTML bool) []byte {
	from = sanitizeHeader(from)
	to = sanitizeHeader(to)
	subject = sanitizeHeader(subject)

	contentType := "text/plain; charset=\"utf-8\""
	if isHTML {
		contentType = "text/html; charset=\"utf-8\""
	}

	date := time.Now().Format(time.RFC1123Z)

	var buf bytes.Buffer
	buf.WriteString("From: ")
	buf.WriteString(from)
	buf.WriteString("\r\n")
	buf.WriteString("To: ")
	buf.WriteString(to)
	buf.WriteString("\r\n")
	buf.WriteString("Subject: ")
	buf.WriteString(subject)
	buf.WriteString("\r\n")
	buf.WriteString("Date: ")
	buf.WriteString(date)
	buf.WriteString("\r\n")
	buf.WriteString("MIME-Version: 1.0\r\n")
	buf.WriteString("Content-Type: ")
	buf.WriteString(contentType)
	buf.WriteString("\r\n\r\n")
	buf.WriteString(body)
	return buf.Bytes()
}

// Header is one extra message header, e.g. List-Unsubscribe. Names and values
// are sanitized like every other header before they reach the wire.
type Header struct {
	Name  string
	Value string
}

// buildMultipartMessage assembles a multipart/alternative message carrying a
// plain-text part and an HTML part. Clients that render HTML use the second
// part; everything else (and every spam filter that distrusts HTML-only mail)
// still gets the text. Like buildMessage it is pure and unit-testable. Extra
// headers, when given, go after the standard ones.
func buildMultipartMessage(from, to, subject, text, html string, extra ...Header) []byte {
	from = sanitizeHeader(from)
	to = sanitizeHeader(to)
	subject = sanitizeHeader(subject)

	var body bytes.Buffer
	mw := multipart.NewWriter(&body)
	for _, part := range []struct{ contentType, content string }{
		{"text/plain; charset=\"utf-8\"", text},
		{"text/html; charset=\"utf-8\"", html},
	} {
		w, err := mw.CreatePart(textproto.MIMEHeader{
			"Content-Type":              {part.contentType},
			"Content-Transfer-Encoding": {"8bit"},
		})
		if err != nil {
			// The writer is backed by a bytes.Buffer; the only failure mode is
			// a closed writer, which cannot happen here.
			continue
		}
		_, _ = w.Write([]byte(part.content))
	}
	_ = mw.Close()

	var buf bytes.Buffer
	buf.WriteString("From: ")
	buf.WriteString(from)
	buf.WriteString("\r\n")
	buf.WriteString("To: ")
	buf.WriteString(to)
	buf.WriteString("\r\n")
	buf.WriteString("Subject: ")
	buf.WriteString(subject)
	buf.WriteString("\r\n")
	buf.WriteString("Date: ")
	buf.WriteString(time.Now().Format(time.RFC1123Z))
	buf.WriteString("\r\n")
	for _, h := range extra {
		name := sanitizeHeader(strings.ReplaceAll(h.Name, ":", ""))
		if name == "" {
			continue
		}
		buf.WriteString(name)
		buf.WriteString(": ")
		buf.WriteString(sanitizeHeader(h.Value))
		buf.WriteString("\r\n")
	}
	buf.WriteString("MIME-Version: 1.0\r\n")
	buf.WriteString("Content-Type: multipart/alternative; boundary=\"")
	buf.WriteString(mw.Boundary())
	buf.WriteString("\"\r\n\r\n")
	buf.Write(body.Bytes())
	return buf.Bytes()
}

// Send delivers an email before returning. Authentication flows must not report
// that a verification or recovery message was sent when the provider rejected
// it. AWS_SES_REGION opts into Amazon SES; SMTP (SMTP_HOST, then SendGrid and
// Brevo) remains available as a fallback and is what a self-host normally uses.
func (s *Service) Send(to, subject, body string, isHTML bool) error {
	return s.send(to, subject, body, isHTML)
}

// SendHTML delivers a styled email with a plain-text alternative. Use it for
// anything a person reads (verification, recovery); the text part is what a
// text-only client shows and what keeps HTML mail out of the spam folder.
func (s *Service) SendHTML(to, subject, html, text string) error {
	return s.SendHTMLWithHeaders(to, subject, html, text, nil)
}

// SendHTMLWithHeaders is SendHTML plus extra headers. The onboarding series
// uses it for List-Unsubscribe, which mail clients turn into a native
// unsubscribe button and which Gmail and Yahoo require of anything that is
// not strictly transactional.
func (s *Service) SendHTMLWithHeaders(to, subject, html, text string, headers []Header) error {
	return s.sendAnyway(to,
		func() error { return s.sendViaSES(s.fromHeader(), to, subject, html, text, headers) },
		buildMultipartMessage(s.fromHeader(), to, subject, text, html, headers...))
}

// SendHTMLWithHeadersOnce submits a message to exactly one configured
// provider. It is for non-critical campaigns where an ambiguous provider
// timeout must not fan out into a duplicate through the normal fallback path.
// Transactional account mail should keep using SendHTMLWithHeaders.
func (s *Service) SendHTMLWithHeadersOnce(to, subject, html, text string, headers []Header) error {
	err := s.sendOnce(to, subject, html, text, headers)
	if err == nil {
		return nil
	}
	// Servers quote the address back; the callers log and store this.
	return watch.As(watch.KindOf(err), errors.New(strings.ReplaceAll(err.Error(), to, "(address)")))
}

func (s *Service) sendOnce(to, subject, html, text string, headers []Header) error {
	if s.sesEnabled() {
		if err := s.sendViaSES(s.fromHeader(), to, subject, html, text, headers); err != nil {
			return err
		}
		return nil
	}

	msg := buildMultipartMessage(s.fromHeader(), to, subject, text, html, headers...)
	for _, provider := range s.smtpProviders() {
		if !provider.configured() {
			continue
		}
		if err := s.deliverSMTP(provider, s.fromAddress(), []string{to}, msg); err != nil {
			return fmt.Errorf("send email via %s: %w", provider.name, err)
		}
		return nil
	}
	return fmt.Errorf("send email: no mail provider configured")
}

// fromAddress is the bare sender address: the SMTP envelope sender, and what
// must be a verified identity at the provider.
func (s *Service) fromAddress() string {
	if s.cfg.MailFromEmail != "" {
		return s.cfg.MailFromEmail
	}
	return "noreply@mitlist.me"
}

// fromHeader is what the recipient sees in the From line: the display name in
// front of the address, "mitlist <noreply@mitlist.me>", so the inbox shows
// the product and not a bare noreply.
func (s *Service) fromHeader() string {
	addr := s.fromAddress()
	name := sanitizeHeader(strings.ReplaceAll(s.cfg.MailFromName, `"`, ""))
	if name == "" {
		return addr
	}
	return name + " <" + addr + ">"
}

func (s *Service) send(to, subject, body string, isHTML bool) error {
	html, text := body, ""
	if !isHTML {
		html, text = "", body
	}
	return s.sendAnyway(to,
		func() error { return s.sendViaSES(s.fromHeader(), to, subject, html, text, nil) },
		buildMessage(s.fromHeader(), to, subject, body, isHTML))
}

// sendAnyway tries every provider set up here until one takes the message:
// SES, then the SMTP ones in their order, those known to be down last. The
// error carries what kind of failure it was (watch.KindOf): an address that
// does not exist is the message's trouble, anything else the provider's.
func (s *Service) sendAnyway(to string, viaSES func() error, msg []byte) error {
	type route struct {
		name    string
		service watch.Service
		send    func() error
	}
	var routes, lastResort []route
	add := func(r route) {
		if s.board.Down(r.service) {
			lastResort = append(lastResort, r)
		} else {
			routes = append(routes, r)
		}
	}
	if s.sesEnabled() {
		add(route{"ses", watch.MailSES, viaSES})
	}
	for _, p := range s.smtpProviders() {
		add(route{p.name, p.service(), func() error { return s.deliverSMTP(p, s.fromAddress(), []string{to}, msg) }})
	}
	var failures []string
	var kind watch.Kind
	for _, r := range append(routes, lastResort...) {
		err := r.send()
		if err == nil {
			return nil
		}
		k := watch.KindOf(err)
		// Every send that fails says so here; a provider that is down is told
		// to a person once, by the watch.
		// Servers quote the address back; it belongs in no log.
		said := strings.ReplaceAll(err.Error(), to, "(address)")
		s.log.Warn().Str("provider", r.name).Str("kind", string(k)).Str("error", said).Msg("email send failed")
		failures = append(failures, r.name+": "+said)
		if kind == "" || k == watch.Recipient {
			kind = k
		}
	}
	if len(failures) == 0 {
		return errors.New("send email: no mail provider configured")
	}
	return watch.As(kind, fmt.Errorf("send email: %s", strings.Join(failures, "; ")))
}
