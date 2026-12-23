package selfhost

import (
	"archive/tar"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/db"
)

// RestoreResult is what a restore brought back.
type RestoreResult struct {
	Backup *Backup
	// Before is the backup made of what was here, nil when nothing was.
	Before *Backup
	Files  int
	// KeysDiffer: .env sets other keys than the backup holds, so people sign
	// in again and connected calendars have to be added again.
	KeysDiffer bool
}

// Restore puts a backup back: the database exactly as it was, every file, and
// the server's keys. The backup is read to its end first, and the database
// changes in one transaction, so a damaged file or a full disk leaves what
// was here untouched. The server itself must be stopped.
func (s *Server) Restore(ctx context.Context, file string) (*RestoreResult, error) {
	unlock, err := s.lock()
	if err != nil {
		return nil, err
	}
	defer unlock()

	b, err := OpenBackup(file)
	if err != nil {
		return nil, err
	}
	if b.Manifest.Format > backupFormat {
		return nil, newerBackup(b.Manifest)
	}
	newest, err := db.NewestMigration()
	if err != nil {
		return nil, err
	}
	if b.Manifest.SchemaVersion > newest {
		return nil, newerBackup(b.Manifest)
	}
	if err := checkArchive(file); err != nil {
		return nil, err
	}

	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return nil, fmt.Errorf("connect to the database: %w", err)
	}
	defer conn.Close(context.Background())
	var others int
	if err := conn.QueryRow(ctx, `SELECT count(*) FROM pg_stat_activity
		WHERE datname = current_database() AND pid <> pg_backend_pid() AND backend_type = 'client backend'`).Scan(&others); err != nil {
		return nil, err
	}
	if others > 0 {
		return nil, &Problem{
			What: "mitlist is still running",
			Fix:  "Stop it first: docker compose stop mitlist. Then run the restore again (./mitlist restore does all of this for you).",
		}
	}

	res := &RestoreResult{Backup: b}
	at, err := schemaVersion(ctx, conn)
	if err != nil {
		return nil, err
	}
	if at > 0 {
		var used bool
		if err := conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM users)").Scan(&used); err != nil {
			return nil, err
		}
		if used {
			if res.Before, err = s.makeBackup(ctx, ReasonBeforeRestore); err != nil {
				return nil, fmt.Errorf("back up what is here first: %w", err)
			}
			defer s.prune()
		}
	}

	keys, dump, files, err := s.unpack(file)
	defer func() { _ = os.Remove(dump) }()
	if err != nil {
		return nil, err
	}
	res.Files = files
	if err := s.restoreDatabase(ctx, dump); err != nil {
		return nil, err
	}
	if err := verifyRows(ctx, conn, b.Manifest.Rows); err != nil {
		return nil, err
	}
	for name, value := range keys {
		// PrepareEnv has filled in this server's own keys by now; what .env
		// itself sets is what the key file does not hold.
		own, _ := readKeys(filepath.Join(os.Getenv("KEYS_PATH"), keysFile))
		if now := os.Getenv(name); now != "" && now != value && own[name] != now {
			res.KeysDiffer = true
		}
	}
	if dir := os.Getenv("KEYS_PATH"); dir != "" && len(keys) > 0 {
		if err := writeKeys(dir, keys); err != nil {
			return nil, err
		}
	}
	return res, nil
}

func newerBackup(m Manifest) error {
	return &Problem{
		What: fmt.Sprintf("this backup was made by mitlist %s, which is newer than the one running here", m.Version),
		Fix:  "Update this server first (./mitlist update), then restore.",
	}
}

func damaged(file string, err error) error {
	return &Problem{
		What: filepath.Base(file) + " is damaged or was cut short",
		Fix:  "Nothing was changed. Copy the file again, or use an older backup.",
		Err:  err,
	}
}

// checkArchive reads a backup to its end and compares it with its own last
// entry, before anything here is touched.
func checkArchive(file string) error {
	f, err := os.Open(file)
	if err != nil {
		return err
	}
	defer f.Close()
	var sum string
	var files int
	var fileBytes int64
	tr := tar.NewReader(f)
	for {
		h, err := tr.Next()
		if err != nil {
			return damaged(file, err)
		}
		switch {
		case h.Name == "database.dump":
			hash := sha256.New()
			if _, err := io.Copy(hash, tr); err != nil {
				return damaged(file, err)
			}
			sum = hex.EncodeToString(hash.Sum(nil))
		case strings.HasPrefix(h.Name, "files/"):
			n, err := io.Copy(io.Discard, tr)
			if err != nil {
				return damaged(file, err)
			}
			files++
			fileBytes += n
		case h.Name == "end.json":
			var end backupEnd
			if err := json.NewDecoder(tr).Decode(&end); err != nil {
				return damaged(file, err)
			}
			if end.DatabaseSHA256 != sum || end.Files != files || end.FileBytes != fileBytes {
				return damaged(file, errors.New("its contents do not match its own list"))
			}
			return nil
		}
	}
}

// unpack puts the files in place and the database dump beside the backups.
func (s *Server) unpack(file string) (keys map[string]string, dump string, files int, err error) {
	f, err := os.Open(file)
	if err != nil {
		return nil, "", 0, err
	}
	defer f.Close()
	var root *os.Root
	if s.cfg.StorageLocalPath != "" {
		if err := os.MkdirAll(s.cfg.StorageLocalPath, 0o750); err != nil {
			return nil, "", 0, err
		}
		if root, err = os.OpenRoot(s.cfg.StorageLocalPath); err != nil {
			return nil, "", 0, err
		}
		defer root.Close()
	}
	tr := tar.NewReader(f)
	for {
		h, err := tr.Next()
		if errors.Is(err, io.EOF) {
			return keys, dump, files, nil
		}
		if err != nil {
			return keys, dump, files, damaged(file, err)
		}
		switch {
		case h.Name == keysFile:
			data, err := io.ReadAll(io.LimitReader(tr, 1<<16))
			if err != nil {
				return keys, dump, files, err
			}
			keys = parseKeys(string(data))
		case h.Name == "database.dump":
			dump = filepath.Join(s.cfg.BackupPath, ".restore.dump")
			if err := writeStream(dump, tr); err != nil {
				return keys, dump, files, s.unwritable(err)
			}
		case strings.HasPrefix(h.Name, "files/"):
			if root == nil {
				return keys, dump, files, &Problem{
					What: "the backup holds photos and this server has no folder for them",
					Fix:  "Set STORAGE_LOCAL_PATH as the compose file in the guide does.",
				}
			}
			name := path.Clean(strings.TrimPrefix(h.Name, "files/"))
			if !filepath.IsLocal(name) {
				return keys, dump, files, damaged(file, fmt.Errorf("odd file name %q", h.Name))
			}
			if err := root.MkdirAll(path.Dir(name), 0o750); err != nil {
				return keys, dump, files, err
			}
			out, err := root.OpenFile(name, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o640)
			if err != nil {
				return keys, dump, files, err
			}
			_, err = io.Copy(out, tr)
			if err := errors.Join(err, out.Close()); err != nil {
				return keys, dump, files, fmt.Errorf("put back %s: %w", name, err)
			}
			files++
		}
	}
}

func writeStream(path string, r io.Reader) error {
	out, err := os.OpenFile(path, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, r)
	return errors.Join(err, out.Close())
}

// restoreDatabase replaces everything in the database with the dump, in one
// transaction: either all of it is there afterwards or nothing changed.
func (s *Server) restoreDatabase(ctx context.Context, dump string) error {
	psql, err := pgCommand(ctx, s.cfg.DatabaseURL, "psql", "--no-psqlrc", "--quiet", "--set=ON_ERROR_STOP=1", "--file=-")
	if err != nil {
		return err
	}
	in, err := psql.StdinPipe()
	if err != nil {
		return err
	}
	var said bytes.Buffer
	psql.Stdout, psql.Stderr = io.Discard, &said
	if err := psql.Start(); err != nil {
		return fmt.Errorf("start psql: %w", err)
	}

	feed := func() error {
		if _, err := io.WriteString(in, "BEGIN;\nSET LOCAL client_min_messages = warning;\nDROP SCHEMA public CASCADE;\nCREATE SCHEMA public;\n"); err != nil {
			return err
		}
		// No database given: pg_restore writes the SQL out.
		read := execCommand(ctx, "pg_restore", "--no-owner", "--no-acl", "--file=-", dump)
		var complaint bytes.Buffer
		read.Stdout, read.Stderr = in, &complaint
		if err := read.Run(); err != nil {
			return pgToolProblem("pg_restore", complaint.Bytes(), err)
		}
		_, err := io.WriteString(in, "\nCOMMIT;\n")
		return err
	}
	// Without the COMMIT, psql's end of input rolls everything back.
	feedErr := feed()
	closeErr := in.Close()
	if err := psql.Wait(); err != nil {
		return fmt.Errorf("nothing was changed, the database refused the backup: %w", pgToolProblem("psql", said.Bytes(), err))
	}
	return errors.Join(feedErr, closeErr)
}

// verifyRows proves the restored database holds what the backup said.
func verifyRows(ctx context.Context, conn *pgx.Conn, want map[string]int64) error {
	tx, err := conn.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	got, err := countRows(ctx, tx)
	if err != nil {
		return err
	}
	var wrong []string
	for table, n := range want {
		if got[table] != n {
			wrong = append(wrong, fmt.Sprintf("%s has %d of %d", table, got[table], n))
		}
	}
	if len(wrong) > 0 {
		sort.Strings(wrong)
		return fmt.Errorf("the restored database is not what the backup says: %s", strings.Join(wrong, ", "))
	}
	return nil
}
