package db

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"time"

	"github.com/golang-migrate/migrate/v4"
	"github.com/golang-migrate/migrate/v4/database"
	_ "github.com/golang-migrate/migrate/v4/database/pgx/v5"
	"github.com/golang-migrate/migrate/v4/source"
	_ "github.com/golang-migrate/migrate/v4/source/file"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// RunMigrations applies all pending database migrations before the API starts
// serving traffic.
func RunMigrations(cfg *config.Config, log *logger.Logger) error {
	src, err := resolveMigrationsSource()
	if err != nil {
		return err
	}
	return MigrateUp(context.Background(), src, cfg.DatabaseURL, 0, log)
}

// MigrateUp applies steps pending migrations from src (0: all of them).
//
// Nodes starting together take turns: the first migrates, the others wait
// and find nothing left to do. A migration a kill or a failure cut short is
// run again: a file is one transaction that also records its version
// (versionedSource), so one recorded as unfinished left nothing behind.
func MigrateUp(ctx context.Context, src, databaseURL string, steps int, log *logger.Logger) error {
	unlock, err := lockMigrations(ctx, databaseURL, log)
	if err != nil {
		return err
	}
	defer unlock()

	// A migration that needs a table something else is reading for a while
	// (the nightly backup reads them all) gives up after its lock_timeout:
	// everyone who opens a page of that table queues up behind it. It comes
	// back when they have had their turn.
	for start := time.Now(); ; {
		err := migrateUp(ctx, src, databaseURL, steps, log)
		var pgErr *pgconn.PgError
		if !errors.As(err, &pgErr) || pgErr.Code != pgerrcode.LockNotAvailable || time.Since(start) > lockPatience {
			return err
		}
		log.Warn().Err(err).Msg("a table is in use (a backup, a long query); trying the migration again")
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(lockPause):
		}
	}
}

const (
	lockPatience = 30 * time.Minute
	lockPause    = 5 * time.Second
)

func migrateUp(ctx context.Context, src, databaseURL string, steps int, log *logger.Logger) error {
	files, err := source.Open(src)
	if err != nil {
		return fmt.Errorf("open migrations: %w", err)
	}
	m, err := migrate.NewWithSourceInstance("file", &versionedSource{Driver: files}, toMigrateDSN(databaseURL))
	if err != nil {
		return fmt.Errorf("create migrator: %w", err)
	}
	defer func() {
		srcErr, dbErr := m.Close()
		if srcErr != nil {
			log.Warn().Err(srcErr).Msg("failed to close migration source cleanly")
		}
		if dbErr != nil {
			log.Warn().Err(dbErr).Msg("failed to close migration database cleanly")
		}
	}()

	if err := repairUnfinishedMigration(ctx, m, files, databaseURL, log); err != nil {
		return err
	}

	if steps > 0 {
		err = m.Steps(steps)
	} else {
		err = m.Up()
	}
	if err != nil {
		if errors.Is(err, migrate.ErrNoChange) {
			log.Info().Str("source", src).Msg("no startup migrations to apply")
			return nil
		}
		return fmt.Errorf("apply migrations: %w", withCause(err))
	}

	version, dirty, err := m.Version()
	if err != nil && !errors.Is(err, migrate.ErrNilVersion) {
		return fmt.Errorf("read migration version: %w", err)
	}

	log.Info().
		Str("source", src).
		Uint("version", version).
		Bool("dirty", dirty).
		Msg("startup migrations applied")

	return nil
}

// withCause makes the Postgres error behind golang-migrate's own findable:
// its Error has no Unwrap, so a database that is only busy or restarting
// looked like a broken migration.
func withCause(err error) error {
	var byValue database.Error
	if errors.As(err, &byValue) && byValue.OrigErr != nil {
		return migrationError{err, byValue.OrigErr}
	}
	var byPointer *database.Error
	if errors.As(err, &byPointer) && byPointer.OrigErr != nil {
		return migrationError{err, byPointer.OrigErr}
	}
	return err
}

type migrationError struct{ said, cause error }

func (e migrationError) Error() string   { return e.said.Error() }
func (e migrationError) Unwrap() []error { return []error{e.said, e.cause} }

// migrationLock is the advisory lock a migrating node holds, apart from
// golang-migrate's own.
const migrationLock int64 = 0x6d69746c697374 // "mitlist"

// lockMigrations waits until this node alone may migrate. It asks again and
// again instead of waiting inside Postgres, as golang-migrate's lock does: a
// blocked pg_advisory_lock call keeps a snapshot open, which CREATE INDEX
// CONCURRENTLY on the migrating node waits for, and Postgres ends the
// deadlock by failing the migration.
func lockMigrations(ctx context.Context, databaseURL string, log *logger.Logger) (unlock func(), err error) {
	conn, err := pgx.Connect(ctx, databaseURL)
	if err != nil {
		return nil, fmt.Errorf("connect to lock migrations: %w", err)
	}
	for said := false; ; said = true {
		var ours bool
		if err := conn.QueryRow(ctx, "SELECT pg_try_advisory_lock($1)", migrationLock).Scan(&ours); err != nil {
			_ = conn.Close(ctx)
			return nil, fmt.Errorf("lock migrations: %w", err)
		}
		if ours {
			// Closing the session lets go of the lock.
			return func() { _ = conn.Close(context.Background()) }, nil
		}
		if !said {
			log.Warn().Msg("another node is migrating the database; waiting for it")
		}
		select {
		case <-ctx.Done():
			_ = conn.Close(context.Background())
			return nil, ctx.Err()
		case <-time.After(500 * time.Millisecond):
		}
	}
}

// versionedSource records a migration's version in the migration's own
// transaction. golang-migrate marks the version unfinished before the file
// and finished after it, each on its own: a node killed in between left a
// database no node would start on.
type versionedSource struct{ source.Driver }

func (s *versionedSource) ReadUp(version uint) (io.ReadCloser, string, error) {
	r, name, err := s.Driver.ReadUp(version)
	if err != nil {
		return nil, "", err
	}
	defer r.Close()
	sql, err := io.ReadAll(r)
	if err != nil {
		return nil, "", err
	}
	if !runsOutsideTransaction(sql) {
		sql = fmt.Appendf(sql, "\n;\nUPDATE schema_migrations SET dirty = false WHERE version = %d;\n", version)
	}
	return io.NopCloser(bytes.NewReader(sql)), name, nil
}

var (
	sqlComments  = regexp.MustCompile(`(?m)--.*$`)
	concurrently = regexp.MustCompile(`(?i)\bCONCURRENTLY\b`)
	indexNames   = regexp.MustCompile(`(?i)\bINDEX\s+CONCURRENTLY\s+(?:IF\s+NOT\s+EXISTS\s+)?"?(\w+)"?`)
)

// runsOutsideTransaction reports whether a file is the single CREATE INDEX
// CONCURRENTLY that cannot share a transaction with anything else.
func runsOutsideTransaction(sql []byte) bool {
	return concurrently.Match(sqlComments.ReplaceAll(sql, nil))
}

// repairUnfinishedMigration lets the version recorded as unfinished run
// again: its transaction was rolled back, or, for an index built
// concurrently, what is left is an invalid index, dropped here.
func repairUnfinishedMigration(ctx context.Context, m *migrate.Migrate, files source.Driver, databaseURL string, log *logger.Logger) error {
	version, dirty, err := m.Version()
	if errors.Is(err, migrate.ErrNilVersion) || err == nil && !dirty {
		return nil
	}
	if err != nil {
		return fmt.Errorf("read migration version: %w", err)
	}
	r, _, err := files.ReadUp(version)
	if err != nil {
		// A version this build does not have: an older node after a newer
		// one failed. Not ours to repair.
		return fmt.Errorf("database left unfinished at migration %d, which this version does not have: %w", version, err)
	}
	defer r.Close()
	sql, err := io.ReadAll(r)
	if err != nil {
		return err
	}
	if runsOutsideTransaction(sql) {
		if err := dropInvalidIndexes(ctx, databaseURL, indexNames.FindAllSubmatch(sql, -1)); err != nil {
			return err
		}
	}
	before := -1
	if prev, err := files.Prev(version); err == nil {
		before = int(prev)
	} else if !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("find the migration before %d: %w", version, err)
	}
	log.Warn().Uint("version", version).Msg("migration was cut short and rolled back; running it again")
	if err := m.Force(before); err != nil {
		return fmt.Errorf("clear unfinished migration %d: %w", version, err)
	}
	return nil
}

func dropInvalidIndexes(ctx context.Context, databaseURL string, names [][][]byte) error {
	conn, err := pgx.Connect(ctx, databaseURL)
	if err != nil {
		return fmt.Errorf("connect to drop unfinished indexes: %w", err)
	}
	defer conn.Close(ctx)
	for _, match := range names {
		name := string(match[1])
		var invalid bool
		err := conn.QueryRow(ctx, "SELECT NOT indisvalid FROM pg_index WHERE indexrelid = to_regclass($1)", name).Scan(&invalid)
		if errors.Is(err, pgx.ErrNoRows) || err == nil && !invalid {
			continue
		}
		if err == nil {
			_, err = conn.Exec(ctx, "DROP INDEX CONCURRENTLY IF EXISTS "+pgx.Identifier{name}.Sanitize())
		}
		if err != nil {
			return fmt.Errorf("drop unfinished index %s: %w", name, err)
		}
	}
	return nil
}

// NewestMigration is the last migration this build knows.
func NewestMigration() (int, error) {
	src, err := resolveMigrationsSource()
	if err != nil {
		return 0, err
	}
	files, err := source.Open(src)
	if err != nil {
		return 0, fmt.Errorf("open migrations: %w", err)
	}
	defer files.Close()
	version, err := files.First()
	if err != nil {
		return 0, fmt.Errorf("read migrations: %w", err)
	}
	for {
		next, err := files.Next(version)
		if errors.Is(err, os.ErrNotExist) {
			return int(version), nil
		}
		if err != nil {
			return 0, fmt.Errorf("read migrations: %w", err)
		}
		version = next
	}
}

func resolveMigrationsSource() (string, error) {
	if source := os.Getenv("MIGRATIONS_PATH"); source != "" {
		if strings.Contains(source, "://") {
			return source, nil
		}

		absSource, err := filepath.Abs(source)
		if err != nil {
			return "", fmt.Errorf("resolve MIGRATIONS_PATH: %w", err)
		}
		return "file://" + filepath.ToSlash(absSource), nil
	}

	_, filename, _, ok := runtime.Caller(0)
	if !ok {
		return "", fmt.Errorf("resolve migrations directory: runtime caller unavailable")
	}

	migrationsDir := filepath.Clean(filepath.Join(filepath.Dir(filename), "..", "..", "migrations"))
	if _, err := os.Stat(migrationsDir); err != nil {
		return "", fmt.Errorf("resolve migrations directory: %w", err)
	}

	return "file://" + filepath.ToSlash(migrationsDir), nil
}

func toMigrateDSN(databaseURL string) string {
	// golang-migrate pgx v5 driver expects the pgx5:// scheme.
	if strings.HasPrefix(databaseURL, "postgres://") {
		return "pgx5" + databaseURL[len("postgres"):]
	}
	if strings.HasPrefix(databaseURL, "postgresql://") {
		return "pgx5" + databaseURL[len("postgresql"):]
	}
	return databaseURL
}
