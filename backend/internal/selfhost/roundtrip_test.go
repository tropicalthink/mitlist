package selfhost

import (
	"context"
	"io"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/db"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// emptyDatabase makes a database of its own beside the test one.
func emptyDatabase(t *testing.T) string {
	t.Helper()
	base := os.Getenv("TEST_DATABASE_URL")
	if base == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	admin, err := pgx.Connect(ctx, base)
	require.NoError(t, err)
	name := "mitlist_selfhost_" + uuid.NewString()[:8]
	_, err = admin.Exec(ctx, "CREATE DATABASE "+name)
	require.NoError(t, err)
	t.Cleanup(func() {
		_, _ = admin.Exec(ctx, "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)")
		_ = admin.Close(ctx)
	})
	u, err := url.Parse(base)
	require.NoError(t, err)
	u.Path = "/" + name
	return u.String()
}

// Everything on one server is on an empty one after a restore, and what was
// on that one before can be had back.
func TestABackupBringsEverythingToAnEmptyServer(t *testing.T) {
	if _, err := exec.LookPath("pg_dump"); err != nil {
		t.Skip("pg_dump is not installed")
	}
	ctx := context.Background()
	exec1 := func(url, sql string, args ...any) {
		c, err := pgx.Connect(ctx, url)
		require.NoError(t, err)
		defer c.Close(ctx)
		_, err = c.Exec(ctx, sql, args...)
		require.NoError(t, err)
	}
	people := func(url string) (n int) {
		c, err := pgx.Connect(ctx, url)
		require.NoError(t, err)
		defer c.Close(ctx)
		require.NoError(t, c.QueryRow(ctx, "SELECT count(*) FROM users").Scan(&n))
		return n
	}
	const add = "INSERT INTO users (id, email, password_hash, first_name, last_name) VALUES ($1, $2, 'x', 'A', 'B')"

	here := testServer(t)
	here.cfg.DatabaseURL = emptyDatabase(t)
	require.NoError(t, db.RunMigrations(here.cfg, logger.New("test")))
	exec1(here.cfg.DatabaseURL, add, uuid.New(), "a@example.com")
	exec1(here.cfg.DatabaseURL, add, uuid.New(), "b@example.com")
	photo := filepath.Join(here.cfg.StorageLocalPath, "objects/a.jpg")
	require.NoError(t, os.MkdirAll(filepath.Dir(photo), 0o750))
	require.NoError(t, os.WriteFile(photo, []byte("a photo"), 0o600))
	clearKeys(t)
	t.Setenv("KEYS_PATH", t.TempDir())
	_, err := ensureKeys(os.Getenv("KEYS_PATH"))
	require.NoError(t, err)
	keys := currentKeys()
	b, err := here.MakeBackup(ctx, ReasonManual)
	if err != nil && strings.Contains(err.Error(), "newer PostgreSQL than this image can back up") {
		t.Skip("this machine's pg_dump is older than the test database (CI installs 14 beside a 16): " + err.Error())
	}
	require.NoError(t, err)
	require.Equal(t, 2, int(b.Manifest.Rows["users"]))

	there := testServer(t)
	there.cfg.DatabaseURL = emptyDatabase(t)
	clearKeys(t)
	t.Setenv("KEYS_PATH", t.TempDir())
	_, err = ensureKeys(os.Getenv("KEYS_PATH"))
	require.NoError(t, err)
	res, err := there.Restore(ctx, b.Path)
	require.NoError(t, err)
	require.Nil(t, res.Before, "there was nothing to keep")
	require.False(t, res.KeysDiffer)
	require.Equal(t, 2, people(there.cfg.DatabaseURL))
	got, err := os.ReadFile(filepath.Join(there.cfg.StorageLocalPath, "objects/a.jpg"))
	require.NoError(t, err)
	require.Equal(t, "a photo", string(got))
	kept, err := readKeys(filepath.Join(os.Getenv("KEYS_PATH"), keysFile))
	require.NoError(t, err)
	require.Equal(t, keys, kept, "everyone stays signed in")

	exec1(there.cfg.DatabaseURL, add, uuid.New(), "c@example.com")
	res, err = there.Restore(ctx, b.Path)
	require.NoError(t, err)
	require.Equal(t, 2, people(there.cfg.DatabaseURL))
	require.NotNil(t, res.Before)
	_, err = there.Restore(ctx, res.Before.Path)
	require.NoError(t, err)
	require.Equal(t, 3, people(there.cfg.DatabaseURL))

	// Someone is still connected: a running server.
	c, err := pgx.Connect(ctx, there.cfg.DatabaseURL)
	require.NoError(t, err)
	defer c.Close(ctx)
	var p *Problem
	_, err = there.Restore(ctx, b.Path)
	require.ErrorAs(t, err, &p)
	require.Contains(t, p.What, "still running")
}

// "They are signed out everywhere" holds for a phone that only has a refresh
// token left too, and for nobody else.
func TestAResetPasswordSignsThePersonOutEverywhere(t *testing.T) {
	ctx := context.Background()
	s := testServer(t)
	s.cfg.DatabaseURL = emptyDatabase(t)
	require.NoError(t, db.RunMigrations(s.cfg, logger.New("test")))
	pool, err := pgxpool.New(ctx, s.cfg.DatabaseURL)
	require.NoError(t, err)
	defer pool.Close()
	sessions := jwtservice.New(s.cfg, pool)
	signIn := func(email string) string {
		id := uuid.New()
		_, err := pool.Exec(ctx, "INSERT INTO users (id, email, password_hash, first_name, last_name) VALUES ($1, $2, 'x', 'A', 'B')", id, email)
		require.NoError(t, err)
		_, refresh, err := sessions.GenerateTokenPair(id.String(), []string{"user"})
		require.NoError(t, err)
		return refresh
	}
	lost, other := signIn("sam@example.com"), signIn("alex@example.com")

	require.NoError(t, runResetPassword(ctx, s, []string{"Sam@example.com"}, io.Discard))

	_, _, err = sessions.RotateRefreshToken(lost)
	require.ErrorIs(t, err, jwtservice.ErrRevokedToken)
	_, _, err = sessions.RotateRefreshToken(other)
	require.NoError(t, err)
	require.Error(t, runResetPassword(ctx, s, []string{"nobody@example.com"}, io.Discard))
}
