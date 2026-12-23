package selfhost

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
)

func clearKeys(t *testing.T) {
	t.Helper()
	for _, name := range keyNames {
		t.Setenv(name, "")
	}
}

func TestKeysAreMadeOnceAndKept(t *testing.T) {
	clearKeys(t)
	dir := t.TempDir()
	made, err := ensureKeys(dir)
	require.NoError(t, err)
	require.Equal(t, keyNames[:3], made, "the web push keys are one pair")
	first := currentKeys()
	require.NotEqual(t, first["SECRET_KEY"], first["SESSION_SECRET_KEY"])
	require.GreaterOrEqual(t, len(first["SECRET_KEY"]), 32)
	require.Len(t, first["VAPID_PRIVATE_KEY"], 43)
	require.Len(t, first["VAPID_PUBLIC_KEY"], 87)
	fi, err := os.Stat(filepath.Join(dir, keysFile))
	require.NoError(t, err)
	require.Equal(t, os.FileMode(0o600), fi.Mode().Perm())

	clearKeys(t) // the next start
	made, err = ensureKeys(dir)
	require.NoError(t, err)
	require.Empty(t, made)
	require.Equal(t, first, currentKeys())
}

// An install from before the key file keeps the keys its .env holds.
func TestKeysInEnvWin(t *testing.T) {
	clearKeys(t)
	mine := strings.Repeat("k", 40)
	t.Setenv("SECRET_KEY", mine)
	t.Setenv("VAPID_PUBLIC_KEY", "half a pair")
	dir := t.TempDir()
	made, err := ensureKeys(dir)
	require.NoError(t, err)
	require.Equal(t, mine, os.Getenv("SECRET_KEY"))
	require.Equal(t, []string{"SESSION_SECRET_KEY", "VAPID_PUBLIC_KEY"}, made)
	require.Len(t, os.Getenv("VAPID_PUBLIC_KEY"), 87, "half a pair is replaced by a whole one")
	kept, err := readKeys(filepath.Join(dir, keysFile))
	require.NoError(t, err)
	require.NotContains(t, kept, "SECRET_KEY", "what .env holds is not copied")
}

func TestPrepareEnvDoesNothingOnTheHostedService(t *testing.T) {
	clearKeys(t)
	t.Setenv("KEYS_PATH", "")
	made, err := PrepareEnv()
	require.NoError(t, err)
	require.Empty(t, made)
	require.Empty(t, os.Getenv("SECRET_KEY"))
}

func testServer(t *testing.T) *Server {
	t.Helper()
	s := New(&config.Config{
		SecretKey: strings.Repeat("s", 32), BackupPath: t.TempDir(), StorageLocalPath: t.TempDir(),
		BackupKeep: 2, APIPrefix: "/api", BackupBeforeUpdate: true, BackupDaily: true,
	}, "1.2.0")
	return s
}

func fakeBackup(t *testing.T, s *Server, reason string, at time.Time) string {
	t.Helper()
	dump := filepath.Join(t.TempDir(), "dump")
	require.NoError(t, os.WriteFile(dump, []byte("the database"), 0o600))
	path := filepath.Join(s.cfg.BackupPath, backupPrefix+at.Format(backupTime)+"-"+reason+backupSuffix)
	require.NoError(t, s.writeArchive(path, dump, Manifest{Format: 1, CreatedAt: at, Reason: reason, Files: s.filesPlan(reason)}))
	return path
}

func TestADamagedBackupIsNoticedBeforeAnythingChanges(t *testing.T) {
	s := testServer(t)
	require.NoError(t, os.MkdirAll(filepath.Join(s.cfg.StorageLocalPath, "objects/groups"), 0o750))
	require.NoError(t, os.WriteFile(filepath.Join(s.cfg.StorageLocalPath, "objects/groups/a.jpg"), []byte(strings.Repeat("x", 5000)), 0o600))
	path := fakeBackup(t, s, ReasonManual, time.Now())
	require.NoError(t, checkArchive(path))

	whole, err := os.ReadFile(path)
	require.NoError(t, err)
	short := filepath.Join(t.TempDir(), "short.tar")
	require.NoError(t, os.WriteFile(short, whole[:len(whole)-3000], 0o600))
	var p *Problem
	require.ErrorAs(t, checkArchive(short), &p)
	require.Contains(t, p.What, "cut short")

	changed := []byte(strings.Replace(string(whole), "the database", "THE DATABASE", 1))
	bad := filepath.Join(t.TempDir(), "bad.tar")
	require.NoError(t, os.WriteFile(bad, changed, 0o600))
	require.ErrorAs(t, checkArchive(bad), &p)
}

func TestOldBackupsGoButNeverTheOnesAskedFor(t *testing.T) {
	s := testServer(t)
	day := time.Date(2026, 12, 1, 3, 30, 0, 0, time.UTC)
	for i := range 5 {
		fakeBackup(t, s, ReasonDaily, day.AddDate(0, 0, i))
		fakeBackup(t, s, ReasonBeforeUpdate, day.AddDate(0, 0, i).Add(time.Hour))
	}
	mine := fakeBackup(t, s, ReasonManual, day.AddDate(-1, 0, 0))
	stranger := filepath.Join(s.cfg.BackupPath, "holiday.tar")
	require.NoError(t, os.WriteFile(stranger, []byte("x"), 0o600))
	s.prune()
	all, err := s.Backups()
	require.NoError(t, err)
	kept := map[string]int{}
	for _, b := range all {
		kept[b.Manifest.Reason]++
	}
	require.Equal(t, map[string]int{ReasonDaily: 2, ReasonBeforeUpdate: 3, ReasonManual: 1}, kept)
	require.FileExists(t, mine)
	require.FileExists(t, stranger)
	require.Equal(t, day.AddDate(0, 0, 4).Add(time.Hour).UTC(), all[0].Manifest.CreatedAt.UTC())
}

func TestTheDailyBackupCatchesUpAfterASleep(t *testing.T) {
	s := testServer(t)
	now := time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	fakeBackup(t, s, ReasonDaily, time.Date(2026, 12, 22, 3, 31, 0, 0, time.UTC))
	require.True(t, s.dailyDue(context.Background()), "asleep at half past three")
	fakeBackup(t, s, ReasonDaily, time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC))
	require.False(t, s.dailyDue(context.Background()))
	now = time.Date(2026, 12, 24, 3, 29, 0, 0, time.UTC)
	require.False(t, s.dailyDue(context.Background()))
	now = now.Add(2 * time.Minute)
	require.True(t, s.dailyDue(context.Background()))
}

func TestBackupStatus(t *testing.T) {
	s := testServer(t)
	require.Equal(t, "none", s.checkBackup().Code)
	fakeBackup(t, s, ReasonBeforeUpdate, time.Now())
	require.Equal(t, "none", s.checkBackup().Code, "a backup without the photos is not enough")
	fakeBackup(t, s, ReasonDaily, time.Now().AddDate(0, 0, -5))
	require.Equal(t, "old", s.checkBackup().Code)
	s.noteOutcome(&Problem{What: "the disk filled up", Fix: "x"})
	require.Equal(t, "failed", s.checkBackup().Code)
	s.noteOutcome(nil)
	fakeBackup(t, s, ReasonManual, time.Now())
	require.Equal(t, "ok", s.checkBackup().Code)
	unlock, err := s.lock()
	require.NoError(t, err)
	require.Equal(t, "running", s.checkBackup().Code)
	unlock()
	s.cfg.BackupPath = ""
	require.Equal(t, "off", s.checkBackup().Code)
}

// startAt serves s at its own address, through through when given.
func startAt(t *testing.T, s *Server, through func(http.Handler) http.Handler) {
	t.Helper()
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api"+ProbePath, s.ServeProbe)
	var h http.Handler = mux
	if through != nil {
		h = through(mux)
	}
	ts := httptest.NewServer(h)
	t.Cleanup(ts.Close)
	s.cfg.FrontendURL = ts.URL
}

func codes(checks []Check) map[string]string {
	got := map[string]string{}
	for _, c := range checks {
		got[c.ID] = c.Code
	}
	return got
}

func TestAddressCheck(t *testing.T) {
	s := testServer(t)
	startAt(t, s, nil)
	require.Equal(t, map[string]string{"address": "ok", "https": "none", "live": "ok"}, codes(s.checkAddress(context.Background())))

	// A proxy that waits for the whole answer before passing any of it on.
	startAt(t, s, func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			rec := httptest.NewRecorder()
			next.ServeHTTP(rec, r)
			_, _ = w.Write(rec.Body.Bytes())
		})
	})
	require.Equal(t, "buffered", codes(s.checkAddress(context.Background()))["live"])

	// Another mitlist, or any website, at that address.
	other := testServer(t)
	other.cfg.SecretKey = strings.Repeat("o", 32)
	startAt(t, other, nil)
	s.cfg.FrontendURL = other.cfg.FrontendURL
	require.Equal(t, "other_server", codes(s.checkAddress(context.Background()))["address"])

	s.cfg.FrontendURL = "http://127.0.0.1:1"
	got := s.checkAddress(context.Background())
	require.Equal(t, "unreachable", codes(got)["address"])
	require.NotContains(t, got[0].Data["reason"], "sig=")

	secure := httptest.NewTLSServer(http.NotFoundHandler())
	t.Cleanup(secure.Close)
	s.cfg.FrontendURL = secure.URL
	require.Equal(t, "bad", codes(s.checkAddress(context.Background()))["https"])
}

// To anyone but the server itself the probe is not there.
func TestTheProbeAnswersOnlyItsOwnServer(t *testing.T) {
	s := testServer(t)
	for _, q := range []string{"", "?at=1&sig=x", "?at=99999999999&sig=" + s.probeMAC("ask", 99999999999)} {
		w := httptest.NewRecorder()
		s.ServeProbe(w, httptest.NewRequest(http.MethodGet, ProbePath+q, nil))
		require.Equal(t, http.StatusNotFound, w.Code, q)
	}
}

func TestNewestVersion(t *testing.T) {
	require.Equal(t, "1.10.0", newestVersion([]string{"latest", "1.9.3", "1.10.0", "1.10", "sha-abc", "1.2.0"}))
	require.Empty(t, newestVersion([]string{"latest"}))
}

// roundTrip answers for the registry without a network.
type roundTrip func(*http.Request) *http.Response

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r), nil }

func TestTheUpdateCheckTellsTheRegistryNothing(t *testing.T) {
	s := testServer(t)
	s.cfg.Image = "ghcr.io/tropicalthink/mitlist"
	require.Nil(t, s.NewUpdates(), "off unless asked for")
	s.cfg.UpdateCheck = true
	u := s.NewUpdates()
	require.NotNil(t, u)
	var asked []string
	u.client.Transport = roundTrip(func(r *http.Request) *http.Response {
		asked = append(asked, r.URL.String())
		require.Equal(t, "mitlist-update-check", r.UserAgent())
		w := httptest.NewRecorder()
		w.Header().Set("Date", time.Now().Add(-10*time.Minute).UTC().Format(http.TimeFormat))
		switch {
		case r.URL.Path == "/token":
			_, _ = w.WriteString(`{"token":"abc"}`)
		case r.Header.Get("Authorization") == "Bearer abc":
			_, _ = w.WriteString(`{"tags":["1.2.0","1.3.0","latest"]}`)
		default:
			w.Header().Set("WWW-Authenticate", `Bearer realm="https://ghcr.io/token",service="ghcr.io",scope="repository:tropicalthink/mitlist-backend:pull"`)
			w.WriteHeader(http.StatusUnauthorized)
		}
		return w.Result()
	})
	c := s.checkVersion(context.Background(), u)
	require.Equal(t, "newer", c.Code)
	require.Equal(t, "1.3.0", c.Data["latest"])
	for _, a := range asked {
		require.NotContains(t, a, "1.2.0")
	}
	n := len(asked)
	_, _ = u.Latest(context.Background())
	require.Len(t, asked, n, "once a day")
	clock, ok := checkClock(u)
	require.True(t, ok)
	require.Equal(t, "wrong", clock.Code)
}

func TestStartErrorsNameTheSetting(t *testing.T) {
	t.Setenv("FRONTEND_URL", "localhost")
	for text, tc := range map[string]struct {
		err  error
		want string
	}{
		"address":  {errors.New("FRONTEND_URL must be an absolute http(s) origin in production"), "MITLIST_URL="},
		"password": {&pgconn.PgError{Code: "28P01"}, "POSTGRES_PASSWORD"},
		"full":     {&pgconn.PgError{Code: "53100"}, "Free some space"},
		"newer":    {&DatabaseNewerError{137, 101}, "MITLIST_TAG"},
		"keys":     {errors.New("SECRET_KEY must be at least 32 characters"), "SECRET_KEY"},
		"setting":  {errors.New("failed to parse BACKUP_KEEP: invalid integer value"), ".env"},
	} {
		p := ExplainStart(tc.err)
		require.Contains(t, p.Fix, tc.want, text)
		require.NotContains(t, p.What, "unexpected", text)
	}
}

// Every code the checks use has a sentence here, and the app has the same
// list (frontend/test/screens/you/server_screen_test.dart reads this file's
// neighbour checks.go).
func TestEveryCheckHasWords(t *testing.T) {
	src, err := os.ReadFile("checks.go")
	require.NoError(t, err)
	found := regexp.MustCompile(`Check\{"(\w+)", \w+, "(\w+)"|\{"(address|https)", \w+, "(\w+)"`).FindAllStringSubmatch(string(src), -1)
	require.Greater(t, len(found), 30)
	for _, m := range found {
		c := Check{ID: m[1] + m[3], Code: m[2] + m[4], Data: map[string]any{}}
		line, _ := c.Say()
		require.NotEqual(t, c.Code, line, "%s/%s has no words", c.ID, c.Code)
		require.NotEmpty(t, c.Title(), c.ID)
	}
}

func TestACertificateNearItsEndIsNoticed(t *testing.T) {
	now := time.Date(2026, 12, 23, 12, 0, 0, 0, time.UTC)
	day := 24 * time.Hour
	for _, c := range []struct {
		life, left time.Duration
		code       string
	}{
		{90 * day, 40 * day, "ok"},
		{90 * day, 10 * day, "soon"},
		{6 * day, 4 * day, "ok"}, // Let's Encrypt's short ones renew every few days
		{6 * day, day, "soon"},
		{12 * time.Hour, 11 * time.Hour, "ok"},
		{365 * day, 60 * day, "ok"},
	} {
		end := now.Add(c.left)
		got := checkHTTPS(true, &tls.ConnectionState{PeerCertificates: []*x509.Certificate{
			{NotBefore: end.Add(-c.life), NotAfter: end},
		}}, now)
		if got.Code != c.code {
			t.Errorf("%v left of %v: %s, want %s", c.left, c.life, got.Code, c.code)
		}
	}
}
