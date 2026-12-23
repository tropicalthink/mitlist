package selfhost

import (
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"strings"
	"syscall"

	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5/pgconn"
)

// ExplainStart turns what stopped the server from starting into what
// happened and what to do, naming the setting to change.
func ExplainStart(err error) *Problem {
	var known *Problem
	if errors.As(err, &known) {
		return known
	}
	var newer *DatabaseNewerError
	if errors.As(err, &newer) {
		return &Problem{
			What: "this database was last used by a newer mitlist than the one starting now",
			Fix:  "Run the newer version again: ./mitlist update (or set MITLIST_TAG=latest in .env, then docker compose pull && docker compose up -d). To really go back, restore the backup made before the update: ./mitlist restore",
			Err:  err,
		}
	}
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case pgerrcode.InvalidPassword, pgerrcode.InvalidAuthorizationSpecification:
			return &Problem{
				What: "the database refused the password",
				Fix:  "POSTGRES_PASSWORD in .env is not the one the database was made with: it keeps its first one. Put the old one back, or give the database the new one: docker compose exec db psql -U " + envOr("POSTGRES_USER", "mitlist") + " -d postgres -c \"ALTER USER " + envOr("POSTGRES_USER", "mitlist") + " PASSWORD 'the one in .env'\"",
				Err:  err,
			}
		case pgerrcode.InvalidCatalogName:
			return &Problem{
				What: "the database server has no database with that name",
				Fix:  "POSTGRES_DB in .env was changed after the first start. Put the old name back (it was mitlist unless you chose another).",
				Err:  err,
			}
		case pgerrcode.DiskFull:
			return &Problem{
				What: "the disk is full, so the database cannot write",
				Fix:  "Free some space (docker image prune -a removes old versions of images), then docker compose up -d. Nothing is lost.",
				Err:  err,
			}
		}
	}
	text := err.Error()
	var dns *net.DNSError
	var netErr *net.OpError
	switch {
	case errors.Is(err, syscall.ENOSPC) || strings.Contains(text, "no space left on device"):
		return &Problem{What: "the disk is full", Fix: "Free some space (docker image prune -a removes old versions of images), then docker compose up -d.", Err: err}
	case errors.As(err, &dns):
		return &Problem{
			What: "there is no database at " + dns.Name,
			Fix:  "The db container is not running, or DATABASE_URL in .env points somewhere else. See docker compose ps and docker compose logs db.",
			Err:  err,
		}
	case strings.Contains(text, "failed to connect") || errors.As(err, &netErr) && netErr.Op == "dial":
		return &Problem{
			What: "the database does not answer",
			Fix:  "See what it says itself: docker compose logs db. After a full disk or a power cut it may need a minute to recover.",
			Err:  err,
		}
	case strings.Contains(text, "FRONTEND_URL"):
		return &Problem{
			What: fmt.Sprintf("MITLIST_URL in .env is not an address other devices can open (it is %q)", os.Getenv("FRONTEND_URL")),
			Fix:  "Set it to what people type in their browser, starting with http:// or https://, for example MITLIST_URL=http://192.168.1.20:8080 or MITLIST_URL=https://mitlist.example.com. localhost only works on the machine itself. Then docker compose up -d.",
			Err:  err,
		}
	case strings.Contains(text, "missing required environment variables") || strings.Contains(text, "SECRET_KEY"):
		return &Problem{
			What: text,
			Fix:  "Leave SECRET_KEY and SESSION_SECRET_KEY empty in .env and use the compose file from the guide: the server then makes its own. To set them yourself, make two different ones with: openssl rand -hex 32",
			Err:  nil,
		}
	case strings.Contains(text, "key file") || strings.Contains(text, "key folder"):
		return &Problem{What: "the server cannot save its own keys", Fix: "The mitlist service needs \"user: \\\"0:0\\\"\" and the keys volume, as in the compose file from the guide.", Err: err}
	case strings.HasPrefix(text, "failed to parse ") || strings.HasPrefix(text, "invalid "):
		return &Problem{What: "a setting in .env cannot be read: " + strings.TrimPrefix(text, "failed to parse "), Fix: "Correct that line in .env, then docker compose up -d."}
	case strings.Contains(text, "apply migrations"):
		return &Problem{
			What: "the update could not change the database",
			Fix:  "Nothing is lost: the step that failed was undone. Go back with ./mitlist restore (pick the newest before-update backup) and MITLIST_TAG set to the version you had, and please report the line below.",
			Err:  err,
		}
	case errors.Is(err, syscall.EADDRINUSE):
		return &Problem{What: "the port is taken by another program", Fix: "Set MITLIST_PORT in .env to a free one, for example 8090, then docker compose up -d.", Err: err}
	}
	return &Problem{What: "something unexpected went wrong", Fix: "Run docker compose logs mitlist and look at the lines above this one.", Err: err}
}

func envOr(name, other string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return other
}

// Print writes a problem as the last thing in the log, where a person
// looking for it looks first.
func (p *Problem) Print(w io.Writer, title string) {
	fmt.Fprintf(w, "\n%s\n\n  What happened: %s.\n  What to do:    %s\n", title, p.What, p.Fix)
	if p.Err != nil {
		fmt.Fprintf(w, "  In detail:     %v\n", p.Err)
	}
	fmt.Fprintln(w)
}
