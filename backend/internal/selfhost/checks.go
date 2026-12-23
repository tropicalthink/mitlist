package selfhost

import (
	"bufio"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/services/mail"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// State is how a check went.
type State string

const (
	OK      State = "ok"
	Off     State = "off"     // not set up, which is fine
	Unknown State = "unknown" // could not be found out
	Warn    State = "warn"
	Fail    State = "fail"
)

// Check is one thing looked at. Code names the sentence for it, which the
// command line says in English (Say) and the app in its own language; Data
// is what goes into that sentence.
type Check struct {
	ID    string         `json:"id"`
	State State          `json:"state"`
	Code  string         `json:"code"`
	Data  map[string]any `json:"data,omitempty"`
}

// Status looks at everything a self-host depends on.
func (s *Server) Status(ctx context.Context, updates *Updates) []Check {
	checks := s.checkAddress(ctx)
	checks = append(checks, s.checkDatabase(ctx), s.checkStorage(), s.checkBackup(), s.checkVersion(ctx, updates))
	if clock, ok := checkClock(updates); ok {
		checks = append(checks, clock)
	}
	return append(checks, s.checkMail(), s.checkPhonePush(ctx), s.checkWebPush(), s.checkSignup())
}

// ---- address, HTTPS and live updates ----

// ProbePath is the route the server asks itself over its public address. It
// answers only a request this server signed.
const ProbePath = "/v1/server/probe"

const (
	probePurpose = "mitlist-server-probe"
	probeWindow  = 5 * time.Minute
	probeGap     = 1200 * time.Millisecond
)

func (s *Server) probeMAC(label string, at int64) string {
	mac := hmac.New(sha256.New, []byte(s.cfg.SecretKey))
	fmt.Fprintf(mac, "%s/%s/%d", probePurpose, label, at)
	return hex.EncodeToString(mac.Sum(nil))
}

// ServeProbe answers the server's own question "does my address lead to me,
// and do live updates get through?": a signature only this server can make,
// a pause, and a second line. A proxy that holds the first line back until
// the second would hold live updates back too. To anyone else it does not
// exist.
func (s *Server) ServeProbe(w http.ResponseWriter, r *http.Request) {
	at, err := strconv.ParseInt(r.URL.Query().Get("at"), 10, 64)
	age := s.now().Sub(time.Unix(at, 0)).Abs()
	if err != nil || age > probeWindow ||
		!hmac.Equal([]byte(r.URL.Query().Get("sig")), []byte(s.probeMAC("ask", at))) {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("X-Accel-Buffering", "no")
	out := http.NewResponseController(w)
	fmt.Fprintf(w, "data: %s\n\n", s.probeMAC("answer", at))
	_ = out.Flush()
	select {
	case <-r.Context().Done():
		return
	case <-time.After(probeGap):
	}
	fmt.Fprint(w, "data: end\n\n")
	_ = out.Flush()
}

func (s *Server) checkAddress(ctx context.Context) []Check {
	address := strings.TrimRight(s.cfg.FrontendURL, "/")
	at := s.now().Unix()
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	ask := fmt.Sprintf("%s%s%s?at=%d&sig=%s", address, strings.TrimRight(s.cfg.APIPrefix, "/"), ProbePath, at, s.probeMAC("ask", at))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, ask, nil)
	if err != nil {
		return []Check{{"address", Fail, "unreachable", map[string]any{"url": address, "reason": err.Error()}}}
	}
	secure := req.URL.Scheme == "https"
	// Its own transport: a kept connection would hide a certificate that has
	// changed since.
	transport := &http.Transport{Proxy: http.ProxyFromEnvironment, DisableKeepAlives: true}
	defer transport.CloseIdleConnections()
	res, err := (&http.Client{Transport: transport}).Do(req)
	if err != nil {
		if reason := certificateTrouble(err); reason != "" {
			return []Check{
				{"address", OK, "ok", map[string]any{"url": address}},
				{"https", Fail, "bad", map[string]any{"reason": reason}},
			}
		}
		var urlErr *url.Error
		if errors.As(err, &urlErr) {
			err = urlErr.Err // without the signed address
		}
		return []Check{
			{"address", Unknown, "unreachable", map[string]any{"url": address, "reason": err.Error()}},
			checkHTTPS(secure, nil, s.now()),
		}
	}
	defer res.Body.Close()
	lines := bufio.NewScanner(io.LimitReader(res.Body, 64<<10))
	var first string
	if lines.Scan() {
		first = lines.Text()
	}
	firstAt := time.Now()
	if res.StatusCode != http.StatusOK || first != "data: "+s.probeMAC("answer", at) {
		return []Check{
			{"address", Fail, "other_server", map[string]any{"url": address, "status": res.StatusCode}},
			checkHTTPS(secure, res.TLS, s.now()),
		}
	}
	for lines.Scan() && lines.Text() != "data: end" {
	}
	live := Check{"live", OK, "ok", nil}
	if time.Since(firstAt) < probeGap/3 {
		live = Check{"live", Fail, "buffered", nil}
	}
	return []Check{
		{"address", OK, "ok", map[string]any{"url": address}},
		checkHTTPS(secure, res.TLS, s.now()),
		live,
	}
}

func checkHTTPS(secure bool, state *tls.ConnectionState, now time.Time) Check {
	if !secure {
		return Check{"https", Warn, "none", nil}
	}
	if state == nil || len(state.PeerCertificates) == 0 {
		return Check{"https", Unknown, "unknown", nil}
	}
	cert := state.PeerCertificates[0]
	left := cert.NotAfter.Sub(now)
	days := int(left.Hours() / 24)
	// A certificate that renews itself does so with a third of its life left,
	// whether that life is a year or six days.
	if left < cert.NotAfter.Sub(cert.NotBefore)/5 && days < 21 {
		return Check{"https", Warn, "soon", map[string]any{"days": days}}
	}
	return Check{"https", OK, "ok", map[string]any{"days": days}}
}

func certificateTrouble(err error) string {
	var invalid x509.CertificateInvalidError
	var host x509.HostnameError
	var authority x509.UnknownAuthorityError
	switch {
	case errors.As(err, &invalid):
		if invalid.Reason == x509.Expired {
			return "it has expired, or this server's clock is wrong"
		}
		return invalid.Error()
	case errors.As(err, &host):
		return "it is for another name"
	case errors.As(err, &authority):
		return "it is signed by nobody phones trust (a self-signed certificate)"
	}
	return ""
}

// ---- the machine ----

func (s *Server) checkDatabase(ctx context.Context) Check {
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return Check{"database", Fail, "down", map[string]any{"reason": ExplainStart(err).What}}
	}
	defer conn.Close(context.Background())
	var size int64
	if err := conn.QueryRow(ctx, "SELECT pg_database_size(current_database())").Scan(&size); err != nil {
		return Check{"database", Fail, "down", map[string]any{"reason": err.Error()}}
	}
	return Check{"database", OK, "ok", map[string]any{"bytes": size}}
}

const (
	lowDisk  = 2 << 30
	fullDisk = 300 << 20
)

func (s *Server) checkStorage() Check {
	if s.cfg.S3BucketName != "" {
		return Check{"storage", OK, "s3", nil}
	}
	dir := s.cfg.StorageLocalPath
	if dir == "" {
		return Check{"storage", Warn, "off", nil}
	}
	if err := tryWrite(dir); err != nil {
		return Check{"storage", Fail, "unwritable", map[string]any{"reason": err.Error()}}
	}
	free, _, err := diskSpace(dir)
	if err != nil {
		return Check{"storage", Unknown, "unknown", nil}
	}
	data := map[string]any{"free_bytes": free}
	switch {
	case free < fullDisk:
		return Check{"storage", Fail, "full", data}
	case free < lowDisk:
		return Check{"storage", Warn, "low", data}
	}
	return Check{"storage", OK, "ok", data}
}

func tryWrite(dir string) error {
	f, err := os.CreateTemp(dir, ".check-*")
	if err != nil {
		return err
	}
	_, err = f.WriteString("ok")
	return errors.Join(err, f.Close(), os.Remove(f.Name()))
}

func (s *Server) checkBackup() Check {
	if !s.BackupsOn() {
		return Check{"backup", Warn, "off", nil}
	}
	unlock, err := s.lock()
	if errors.Is(err, errBackupBusy) {
		return Check{"backup", OK, "running", nil}
	}
	if err != nil {
		return Check{"backup", Fail, "failed", map[string]any{"reason": ExplainStart(err).What}}
	}
	unlock()
	all, err := s.Backups()
	if err != nil {
		return Check{"backup", Fail, "failed", map[string]any{"reason": err.Error()}}
	}
	// One made before an update has no photos in it: the last whole one counts.
	var last *Backup
	for i := range all {
		if all[i].Manifest.Reason != ReasonBeforeUpdate {
			last = &all[i]
			break
		}
	}
	if f := s.lastFailure(); f != nil && (last == nil || f.At.After(last.Manifest.CreatedAt)) {
		return Check{"backup", Fail, "failed", map[string]any{"reason": f.What, "at": f.At}}
	}
	if last == nil {
		return Check{"backup", Unknown, "none", nil}
	}
	data := map[string]any{"at": last.Manifest.CreatedAt, "bytes": last.Size, "count": len(all)}
	if s.now().Sub(last.Manifest.CreatedAt) > 3*24*time.Hour {
		return Check{"backup", Warn, "old", data}
	}
	return Check{"backup", OK, "ok", data}
}

func (s *Server) checkVersion(ctx context.Context, updates *Updates) Check {
	data := map[string]any{"version": s.version}
	mine, released := parseVersion(s.version)
	if !released {
		return Check{"version", OK, "built_here", data}
	}
	if updates == nil {
		return Check{"version", Off, "unchecked", data}
	}
	latest, err := updates.Latest(ctx)
	theirs, ok := parseVersion(latest)
	if err != nil || !ok {
		return Check{"version", Unknown, "unknown", data}
	}
	if mine.less(theirs) {
		data["latest"] = latest
		return Check{"version", Warn, "newer", data}
	}
	return Check{"version", OK, "current", data}
}

func checkClock(updates *Updates) (Check, bool) {
	drift, known := updates.ClockDrift()
	if !known {
		return Check{}, false
	}
	if drift.Abs() > 2*time.Minute {
		return Check{"clock", Fail, "wrong", map[string]any{"minutes": int(drift.Abs().Minutes())}}, true
	}
	return Check{"clock", OK, "ok", nil}, true
}

// ---- messages out ----

func (s *Server) checkMail() Check {
	if !s.cfg.EmailConfigured() {
		return Check{"mail", Off, "off", nil}
	}
	if err := mail.New(s.cfg, logger.New(s.cfg.Environment)).CheckSMTP(); err != nil {
		return Check{"mail", Fail, "failed", map[string]any{"reason": err.Error()}}
	}
	return Check{"mail", OK, "ok", nil}
}

func (s *Server) checkPhonePush(ctx context.Context) Check {
	switch {
	case s.cfg.PushRelayURL != "":
		ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.TrimRight(s.cfg.PushRelayURL, "/")+"/healthz", nil)
		if err == nil {
			var res *http.Response
			if res, err = http.DefaultClient.Do(req); err == nil {
				_ = res.Body.Close()
				if res.StatusCode != http.StatusOK {
					err = errors.New(res.Status)
				}
			}
		}
		if err != nil {
			return Check{"phone_push", Fail, "relay_down", map[string]any{"reason": err.Error()}}
		}
		return Check{"phone_push", OK, "relay", nil}
	case s.cfg.FirebaseProjectID != "" && s.cfg.FirebaseServiceAccount != "":
		return Check{"phone_push", OK, "own", nil}
	}
	return Check{"phone_push", Off, "off", nil}
}

func (s *Server) checkWebPush() Check {
	switch {
	case s.cfg.VapidPublicKey == "" || s.cfg.VapidPrivateKey == "":
		return Check{"web_push", Off, "off", nil}
	case !strings.HasPrefix(s.cfg.FrontendURL, "https://"):
		return Check{"web_push", Off, "needs_https", nil}
	}
	return Check{"web_push", OK, "ok", nil}
}

func (s *Server) checkSignup() Check {
	mode := s.cfg.SignupMode
	if mode == "" {
		mode = "open"
	}
	return Check{"signup", OK, mode, nil}
}

// ---- in words ----

// Title is what a check is about.
func (c Check) Title() string {
	return map[string]string{
		"address": "Address", "https": "HTTPS", "live": "Live updates", "database": "Database",
		"storage": "Photos and disk", "backup": "Backups", "version": "Version", "clock": "Clock",
		"mail": "Email", "phone_push": "Phone notifications", "web_push": "Browser notifications",
		"signup": "New accounts", "owner": "Owner",
	}[c.ID]
}

func (c Check) text(key string) string { return fmt.Sprint(c.Data[key]) }

func (c Check) bytes(key string) string {
	n, _ := c.Data[key].(int64)
	return humanBytes(n)
}

func (c Check) ago(key string) string {
	at, ok := c.Data[key].(time.Time)
	if !ok {
		return "at an unknown time"
	}
	switch d := time.Since(at); {
	case d < 2*time.Minute:
		return "just now"
	case d < 2*time.Hour:
		return fmt.Sprintf("%d minutes ago", int(d.Minutes()))
	case d < 48*time.Hour:
		return fmt.Sprintf("%d hours ago", int(d.Hours()))
	default:
		return fmt.Sprintf("%d days ago", int(d.Hours()/24))
	}
}

// Say puts a check into words: how it is, and the one step that fixes it
// (empty when there is nothing to do).
func (c Check) Say() (line, fix string) {
	switch c.ID + "/" + c.Code {
	case "address/ok":
		return c.text("url") + " opens this server.", ""
	case "address/unreachable":
		return "This server could not open " + c.text("url") + " itself (" + c.text("reason") + ").",
			"Open that address on a phone with Wi-Fi off. If it works there, all is well: some routers do not let a server reach itself. If not, check MITLIST_URL in .env and that the address points here."
	case "address/other_server":
		return c.text("url") + " answers, but it is not this server (status " + c.text("status") + ").",
			"MITLIST_URL in .env has to be the address people open. If it is, your proxy sends it somewhere else: point it at this machine's port 8080 (MITLIST_PORT), the whole site and not only a path."
	case "https/ok":
		return "The certificate is good for " + c.text("days") + " more days.", ""
	case "https/soon":
		return "The certificate ends in " + c.text("days") + " days and has not renewed itself.",
			"Look at whatever makes your certificate (Caddy, your proxy or Tailscale): port 80 has to be reachable for most of them."
	case "https/none":
		return "People open mitlist without HTTPS. It works in a browser at home, but not in the phone app, and there is no installing it, no camera and no notifications.",
			"Give it an https address: Tailscale is the quickest, see the guide under HTTPS."
	case "https/bad":
		return "Phones and browsers refuse the certificate: " + c.text("reason") + ".",
			"Use a certificate from Let's Encrypt (the bundled Caddy gets one) or an address from Tailscale or a tunnel."
	case "https/unknown":
		return "Could not look at the certificate.", ""
	case "live/ok":
		return "Changes reach other phones at once.", ""
	case "live/buffered":
		return "Your proxy holds live updates back, so changes reach other phones late.",
			"Turn response buffering off in the proxy (nginx: proxy_buffering off)."
	case "database/ok":
		return "Working, " + c.bytes("bytes") + ".", ""
	case "database/down":
		return "Not working: " + c.text("reason") + ".", "Look at docker compose logs db."
	case "storage/ok":
		return c.bytes("free_bytes") + " free.", ""
	case "storage/low":
		return "Only " + c.bytes("free_bytes") + " free.", "Free some space soon: a full disk stops the database."
	case "storage/full":
		return "The disk is full (" + c.bytes("free_bytes") + " left).", "Free some space now. docker image prune -a removes old versions of images."
	case "storage/s3":
		return "Photos are kept in your S3 bucket.", ""
	case "storage/off":
		return "There is nowhere to keep photos, so adding one fails.", "Set STORAGE_LOCAL_PATH as the compose file in the guide does."
	case "storage/unwritable":
		return "Photos cannot be saved: " + c.text("reason") + ".", "Run docker compose up -d with the compose file from the guide, which sorts out the folder's owner."
	case "storage/unknown":
		return "Could not see how full the disk is.", ""
	case "backup/ok":
		return "Last one " + c.ago("at") + " (" + c.bytes("bytes") + "), " + c.text("count") + " kept. Copy the backups folder to another machine now and then.", ""
	case "backup/running":
		return "Being made right now.", ""
	case "backup/none":
		return "None yet. The first is made tonight.", "To make one now: ./mitlist backup"
	case "backup/old":
		return "The last one is from " + c.ago("at") + ".", "Run ./mitlist backup and see what it says."
	case "backup/failed":
		return "The last one failed: " + c.text("reason") + ".", "Run ./mitlist backup: it says what to do."
	case "backup/off":
		return "Off. If this machine breaks, everything is gone.", errNoBackupPath.Fix
	case "version/current":
		return c.text("version") + ", the newest.", ""
	case "version/newer":
		return c.text("version") + ". Version " + c.text("latest") + " is out.",
			"Run ./mitlist update (or docker compose pull && docker compose up -d). It backs up first."
	case "version/unknown":
		return c.text("version") + ". Could not find out whether there is a newer one.", ""
	case "version/unchecked":
		return c.text("version") + ". Looking for newer ones is off (UPDATE_CHECK).", ""
	case "version/built_here":
		return "Built on this machine (" + c.text("version") + ").", ""
	case "clock/ok":
		return "Right.", ""
	case "clock/wrong":
		return "Wrong by " + c.text("minutes") + " minutes. Sign-in and reminders depend on it.",
			"Turn on time sync on the machine: sudo timedatectl set-ntp true"
	case "mail/ok":
		return "The mail server lets us in.", ""
	case "mail/off":
		return "Off, so a forgotten password cannot be reset from the app.", "Optional: set SMTP_HOST in .env, see the guide under Email."
	case "mail/failed":
		return "The mail server refused: " + c.text("reason") + ".", "Check the SMTP_ lines in .env. Many providers want an app password here, not your own."
	case "phone_push/relay":
		return "On, through the mitlist relay.", ""
	case "phone_push/own":
		return "On, with your own Firebase project.", ""
	case "phone_push/off":
		return "Off.", "Optional: add PUSH_RELAY_URL=https://push.mitlist.me to .env."
	case "phone_push/relay_down":
		return "The relay does not answer (" + c.text("reason") + ").", "Usually passes by itself. If not, check that this machine can reach the internet."
	case "web_push/ok":
		return "On.", ""
	case "web_push/off":
		return "Off: there are no web push keys.", "Leave both VAPID_ keys empty in .env and use the compose file from the guide: the server makes them."
	case "web_push/needs_https":
		return "Off: browsers allow them only over HTTPS.", ""
	case "signup/open":
		return "Anyone who can open the address can make one.", "Optional: SIGNUP_MODE=invite in .env lets in only people someone invited."
	case "signup/invite":
		return "Only people someone invited can make one.", ""
	case "signup/closed":
		return "Nobody can make one. Use SIGNUP_MODE=invite when someone should join.", ""
	}
	return c.Code, ""
}
