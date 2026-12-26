package selfhost

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/services/mail"
	passwordservice "github.com/mitlist-app/mitlist/internal/services/password"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

const usage = `mitlist, commands for whoever runs the server:

  doctor                    look at everything and say what to fix
  outages [--json]          what the server has found not to work
  backup                    make a backup now
  backups                   list the backups there are
  restore <file|newest>     put a backup back (stop the server first)
  test-mail <address>       send a test email
  reset-password <email>    give someone a new password
  version                   which version this is

In the folder with your compose file: ./mitlist <command>, or
docker compose exec mitlist mitlist <command>.
`

// RunCommand runs a command given to the server's program instead of
// starting the server. ran is false when none was given.
func RunCommand(args []string, version string, out io.Writer) (code int, ran bool) {
	if len(args) == 0 || strings.HasPrefix(args[0], "-") {
		return 0, false
	}
	command, rest := args[0], args[1:]
	switch command {
	case "version":
		fmt.Fprintln(out, version)
		return 0, true
	case "help":
		fmt.Fprint(out, usage)
		return 0, true
	}
	run := map[string]func(context.Context, *Server, []string, io.Writer) error{
		"doctor": runDoctor, "outages": runOutages, "backup": runBackup, "backups": runBackups, "restore": runRestore,
		"test-mail": runTestMail, "reset-password": runResetPassword,
	}[command]
	if run == nil {
		fmt.Fprintf(out, "There is no command %q.\n\n%s", command, usage)
		return 2, true
	}
	if _, err := PrepareEnv(); err != nil {
		ExplainStart(err).Print(out, "That did not work.")
		return 1, true
	}
	cfg, err := config.Load()
	if err != nil {
		ExplainStart(err).Print(out, "A setting is wrong.")
		return 1, true
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Hour)
	defer cancel()
	if err := run(ctx, New(cfg, version), rest, out); err != nil {
		if !errors.Is(err, errSaid) {
			ExplainStart(err).Print(out, "That did not work.")
		}
		return 1, true
	}
	return 0, true
}

// errSaid: the command has said what is wrong itself.
var errSaid = errors.New("already said")

func runDoctor(ctx context.Context, s *Server, _ []string, out io.Writer) error {
	fmt.Fprintf(out, "mitlist %s\n\n", s.version)
	checks := s.Status(ctx, s.NewUpdates())
	checks = append(checks, s.ownerCheck(ctx))
	mark := map[State]string{OK: "ok", Off: "off", Unknown: "?", Warn: "look", Fail: "FIX"}
	fixes, looks := 0, 0
	for _, c := range checks {
		line, fix := c.Say()
		if c.ID == "owner" {
			line = c.text("line")
		}
		fmt.Fprintf(out, "  %-5s %-22s %s\n", mark[c.State], c.Title(), line)
		if fix != "" {
			fmt.Fprintf(out, "  %-5s %-22s -> %s\n", "", "", fix)
		}
		switch c.State {
		case Fail:
			fixes++
		case Warn:
			looks++
		}
	}
	switch {
	case fixes > 0:
		fmt.Fprintf(out, "\n%d to fix.\n", fixes)
		return errSaid
	case looks > 0:
		fmt.Fprintf(out, "\nRunning. %d worth a look.\n", looks)
	default:
		fmt.Fprint(out, "\nAll well.\n")
	}
	return nil
}

// runOutages says what the running server has found not to work, for a
// monitor on the same machine: `docker exec <container> mitlist outages --json`.
func runOutages(ctx context.Context, s *Server, args []string, out io.Writer) error {
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer conn.Close(context.Background())
	now, err := watch.ReadNow(ctx, conn)
	if err != nil {
		return err
	}
	return writeOutages(out, slices.DeleteFunc(now.Open, func(o watch.Outage) bool { return !o.Still }), len(args) > 0 && args[0] == "--json")
}

func writeOutages(out io.Writer, open []watch.Outage, asJSON bool) error {
	type line struct {
		Service string    `json:"service"`
		Title   string    `json:"title"`
		Since   time.Time `json:"since"`
	}
	lines := make([]line, 0, len(open))
	for _, o := range open {
		lines = append(lines, line{string(o.Service), fmt.Sprintf("%s: %s (since %s UTC)", o.Service.Title(), o.Kind.Why(),
			o.OpenedAt.UTC().Format("2 January 15:04")), o.OpenedAt.UTC()})
	}
	if asJSON {
		return json.NewEncoder(out).Encode(lines)
	}
	if len(lines) == 0 {
		fmt.Fprintln(out, "Nothing.")
	}
	for _, l := range lines {
		fmt.Fprintln(out, l.Title)
	}
	return nil
}

func (s *Server) ownerCheck(ctx context.Context) Check {
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return Check{"owner", Unknown, "", map[string]any{"line": "Not known while the database is down."}}
	}
	defer conn.Close(context.Background())
	id, found, err := s.Owner(ctx, conn)
	if err != nil || !found {
		var anyone bool
		_ = conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM users WHERE NOT is_guest AND is_active)").Scan(&anyone)
		if !anyone {
			return Check{"owner", Unknown, "", map[string]any{"line": "Nobody yet. Open the address and make the first account: it is the owner's."}}
		}
		return Check{"owner", Unknown, "", map[string]any{"line": "Nobody. Set SERVER_OWNER_EMAIL in .env to the account that may see this page in the app."}}
	}
	var email string
	_ = conn.QueryRow(ctx, "SELECT email FROM users WHERE id = $1", id).Scan(&email)
	return Check{"owner", OK, "", map[string]any{"line": email + " sees this in the app too, under You, About and support."}}
}

func runBackup(ctx context.Context, s *Server, _ []string, out io.Writer) error {
	b, err := s.MakeBackup(ctx, ReasonManual)
	if err != nil {
		return err
	}
	fmt.Fprintf(out, "Made backups/%s (%s).\n", filepath.Base(b.Path), humanBytes(b.Size))
	if b.Manifest.Files == "s3" {
		fmt.Fprintln(out, "Photos are in your S3 bucket and not in this file: back the bucket up too.")
	}
	fmt.Fprintln(out, "It holds everything, passwords and keys included. Copy it to another machine and keep it private.")
	return nil
}

func runBackups(_ context.Context, s *Server, _ []string, out io.Writer) error {
	all, err := s.Backups()
	if err != nil {
		return err
	}
	if len(all) == 0 {
		fmt.Fprintln(out, "No backups yet.")
	}
	for _, b := range all {
		fmt.Fprintf(out, "%s  %8s  mitlist %-8s %d people, %d list items\n", filepath.Base(b.Path), humanBytes(b.Size),
			b.Manifest.Version, b.Manifest.Rows["users"], b.Manifest.Rows["list_items"])
	}
	return nil
}

func (s *Server) findBackup(name string) (*Backup, error) {
	if name != "newest" {
		if filepath.Base(name) == name && s.BackupsOn() {
			name = filepath.Join(s.cfg.BackupPath, name)
		}
		b, err := OpenBackup(name)
		if errors.Is(err, os.ErrNotExist) {
			return nil, &Problem{What: "there is no file " + name, Fix: "Put the backup into the backups folder next to the compose file and give its name. ./mitlist backups lists them."}
		}
		return b, err
	}
	all, err := s.Backups()
	if err != nil {
		return nil, err
	}
	if len(all) == 0 {
		return nil, &Problem{What: "there are no backups here", Fix: "Copy one into the backups folder next to the compose file, then try again."}
	}
	return &all[0], nil
}

func runRestore(ctx context.Context, s *Server, args []string, out io.Writer) error {
	name, yes := "", false
	for _, a := range args {
		if a == "--yes" {
			yes = true
		} else {
			name = a
		}
	}
	if name == "" {
		_ = runBackups(ctx, s, nil, out)
		return &Problem{What: "no backup was named", Fix: "Add one of the names above, or newest."}
	}
	b, err := s.findBackup(name)
	if err != nil {
		return err
	}
	m := b.Manifest
	fmt.Fprintf(out, "%s\n  from %s, mitlist %s: %d people, %d households, %d list items, %d expenses\n",
		filepath.Base(b.Path), m.CreatedAt.Local().Format("2 January 2006 15:04"), m.Version,
		m.Rows["users"], m.Rows["groups"], m.Rows["list_items"], m.Rows["expenses"])
	if !yes {
		fmt.Fprint(out, "This replaces everything on this server. A backup of what is here now is made first. Go on? [y/N] ")
		answer, _ := bufio.NewReader(os.Stdin).ReadString('\n')
		if a := strings.ToLower(strings.TrimSpace(answer)); a != "y" && a != "yes" {
			fmt.Fprintln(out, "Nothing was changed.")
			return errSaid
		}
	}
	res, err := s.Restore(ctx, b.Path)
	if err != nil {
		return err
	}
	fmt.Fprintf(out, "Restored: every table has the rows the backup counted, and %d files are back.\n", res.Files)
	if res.Before != nil {
		fmt.Fprintf(out, "What was here before is in backups/%s.\n", filepath.Base(res.Before.Path))
	}
	switch m.Files {
	case "s3":
		fmt.Fprintln(out, "Photos were in an S3 bucket: give this server the same S3_ settings.")
	case "left-out":
		fmt.Fprintln(out, "This backup holds the database only. The photos on this server were left as they are.")
	}
	if res.KeysDiffer {
		fmt.Fprintln(out, "SECRET_KEY or SESSION_SECRET_KEY in .env is not the backup's, so everyone signs in again and connected calendars have to be added again. To avoid that, empty those two lines in .env: the backup's own keys are then used.")
	}
	return nil
}

func runTestMail(_ context.Context, s *Server, args []string, out io.Writer) error {
	if len(args) != 1 || !strings.Contains(args[0], "@") {
		return &Problem{What: "no address was given", Fix: "For example: ./mitlist test-mail you@example.com"}
	}
	if !s.cfg.EmailConfigured() {
		return &Problem{What: "email is off", Fix: "Set SMTP_HOST and the other SMTP_ lines in .env (the guide has them under Email), then docker compose up -d."}
	}
	err := mail.New(s.cfg, logger.New(s.cfg.Environment)).Send(args[0], "mitlist can send email",
		"This is the test you asked for. Email works on your mitlist at "+s.cfg.FrontendURL+".\n", false)
	if err != nil {
		return &Problem{What: "the mail server refused", Fix: "Check the SMTP_ lines in .env. Many providers want an app password here, not your own, and MAIL_FROM_EMAIL has to be an address you may send from.", Err: err}
	}
	fmt.Fprintf(out, "Sent. If nothing arrives at %s, look in the spam folder.\n", args[0])
	return nil
}

func runResetPassword(ctx context.Context, s *Server, args []string, out io.Writer) error {
	if len(args) != 1 {
		return &Problem{What: "no email address was given", Fix: "For example: ./mitlist reset-password sam@example.com"}
	}
	password := rand.Text()[:16]
	hash, err := passwordservice.New().Hash(password)
	if err != nil {
		return err
	}
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer conn.Close(context.Background())
	// The sessions too: a refresh asks only whether its session is revoked.
	done, err := conn.Exec(ctx, `WITH who AS (
			UPDATE users SET password_hash = $1, auth_valid_after = NOW(), updated_at = NOW()
			WHERE lower(email) = lower($2) AND deleted_at IS NULL AND NOT is_guest
			RETURNING id
		), signed_out AS (
			UPDATE auth_sessions SET revoked_at = NOW()
			WHERE user_id IN (SELECT id FROM who) AND revoked_at IS NULL
		)
		SELECT id FROM who`, hash, strings.TrimSpace(args[0]))
	if err != nil {
		return err
	}
	if done.RowsAffected() == 0 {
		return &Problem{What: "nobody here has the address " + args[0], Fix: "Check the spelling: it is the address they signed up with."}
	}
	fmt.Fprintf(out, "New password for %s: %s\nThey are signed out everywhere and can change it in the app under You.\n", args[0], password)
	return nil
}

type rowQuerier interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

// Owner is who may see the server's status in the app: the account with
// SERVER_OWNER_EMAIL, else the server's very first account. Households have
// no admin, and nobody else is told anything about the server. When the
// first account is gone nobody follows by themselves.
func (s *Server) Owner(ctx context.Context, q rowQuerier) (uuid.UUID, bool, error) {
	sql, args := `SELECT id, NOT is_guest AND is_active AND deleted_at IS NULL FROM users ORDER BY created_at, id LIMIT 1`, []any{}
	if email := strings.TrimSpace(s.cfg.ServerOwnerEmail); email != "" {
		sql, args = `SELECT id, NOT is_guest AND is_active FROM users WHERE lower(email) = lower($1) AND deleted_at IS NULL`, []any{email}
	}
	var id uuid.UUID
	var may bool
	err := q.QueryRow(ctx, sql, args...).Scan(&id, &may)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, false, nil
	}
	return id, may, err
}
