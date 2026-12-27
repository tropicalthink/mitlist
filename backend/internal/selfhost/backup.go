package selfhost

import (
	"archive/tar"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/internal/disk"
	"github.com/mitlist-app/mitlist/internal/safego"
)

// A backup is one tar file that holds everything a server needs to start
// again on an empty machine:
//
//	manifest.json   what it is: when, which version, how many rows per table
//	keys.env        the server's own keys, so nobody is signed out
//	database.dump   pg_dump's custom format
//	files/...       photos and receipts, unless they live in S3
//	end.json        written last: a file without it was cut short
//
// It is written under another name and renamed once complete, so a file with
// a backup's name is a whole backup.

// Why a backup was made. It is part of the file's name.
const (
	ReasonDaily         = "daily"
	ReasonManual        = "manual"
	ReasonBeforeUpdate  = "before-update"
	ReasonBeforeRestore = "before-restore"
)

const (
	backupFormat = 1
	backupPrefix = "mitlist-"
	backupSuffix = ".tar"
	backupTime   = "2006-01-02-150405"
	// keepSafety is how many backups made before an update, and before a
	// restore, are kept.
	keepSafety = 3
	// spareRoom is left on the disk after a backup, so making one never is
	// what stops the database.
	spareRoom = 200 << 20
)

// Manifest says what a backup holds.
type Manifest struct {
	Format        int              `json:"format"`
	CreatedAt     time.Time        `json:"created_at"`
	Reason        string           `json:"reason"`
	Version       string           `json:"version"`
	SchemaVersion int              `json:"schema_version"`
	Address       string           `json:"address"`
	Rows          map[string]int64 `json:"rows"`
	// Files says where the photos are: "included", "s3" (in the bucket, not
	// here) or "left-out" (a backup of the database alone, before an update).
	Files string `json:"files"`
}

type backupEnd struct {
	DatabaseSHA256 string `json:"database_sha256"`
	Files          int    `json:"files"`
	FileBytes      int64  `json:"file_bytes"`
}

// Backup is one backup on disk.
type Backup struct {
	Path     string
	Size     int64
	Manifest Manifest
}

// Server is what this package knows about the server it looks after.
type Server struct {
	cfg     *config.Config
	version string
	now     func() time.Time
	// diskSpace is what is free on the disk a folder is on, and its size.
	diskSpace func(path string) (free, total int64, err error)
}

// New returns the self-host tools for a server's settings.
func New(cfg *config.Config, version string) *Server {
	return &Server{cfg: cfg, version: version, now: time.Now, diskSpace: disk.Space}
}

// BackupsOn reports whether the server has somewhere to put backups.
func (s *Server) BackupsOn() bool { return s.cfg.BackupPath != "" }

// Problem is an error a person can act on: what happened and what to do.
type Problem struct {
	What string
	Fix  string
	Err  error
}

func (p *Problem) Error() string {
	if p.Err != nil {
		return p.What + ": " + p.Err.Error()
	}
	return p.What
}

func (p *Problem) Unwrap() error { return p.Err }

var errNoBackupPath = &Problem{
	What: "this server has no backup folder",
	Fix:  "Add the line \"- ./backups:/backups\" under mitlist's volumes and BACKUP_PATH: /backups under its environment (the compose file in the guide has both), then run docker compose up -d.",
}

var errBackupBusy = &Problem{
	What: "another backup or restore is running",
	Fix:  "Wait until it is done, then try again.",
}

// lock keeps one backup or restore going at a time, the server's own daily
// one and a person's included.
func (s *Server) lock() (unlock func(), err error) {
	if !s.BackupsOn() {
		return nil, errNoBackupPath
	}
	f, err := os.OpenFile(filepath.Join(s.cfg.BackupPath, ".lock"), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil, s.unwritable(err)
	}
	if err := lockFile(f); err != nil {
		_ = f.Close()
		return nil, errBackupBusy
	}
	return func() { _ = f.Close() }, nil
}

func (s *Server) unwritable(err error) error {
	return &Problem{
		What: "the backup folder cannot be written to",
		Fix:  fmt.Sprintf("On the server, make the folder yours: sudo chown -R 1000:1000 backups (next to the compose file), then docker compose restart mitlist. The server runs as user %d.", os.Getuid()),
		Err:  err,
	}
}

// MakeBackup backs the server up now.
func (s *Server) MakeBackup(ctx context.Context, reason string) (*Backup, error) {
	unlock, err := s.lock()
	if err != nil {
		return nil, err
	}
	return s.makeLocked(ctx, reason, unlock)
}

// StartBackup begins a backup and returns; Status says when it is done.
func (s *Server) StartBackup() error {
	unlock, err := s.lock()
	if err != nil {
		return err
	}
	safego.Go("selfhost-backup", func() {
		ctx, cancel := context.WithTimeout(context.Background(), time.Hour)
		defer cancel()
		_, _ = s.makeLocked(ctx, ReasonManual, unlock)
	})
	return nil
}

func (s *Server) makeLocked(ctx context.Context, reason string, unlock func()) (*Backup, error) {
	defer unlock()
	b, err := s.makeBackup(ctx, reason)
	s.noteOutcome(err)
	if err != nil {
		return nil, err
	}
	s.prune()
	return b, nil
}

func (s *Server) makeBackup(ctx context.Context, reason string) (*Backup, error) {
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return nil, fmt.Errorf("connect to the database: %w", err)
	}
	defer conn.Close(context.Background())

	m := Manifest{
		Format: backupFormat, CreatedAt: s.now().UTC().Truncate(time.Second), Reason: reason,
		Version: s.version, Address: s.cfg.FrontendURL, Files: s.filesPlan(reason),
	}
	var databaseSize int64
	if err := conn.QueryRow(ctx, "SELECT pg_database_size(current_database())").Scan(&databaseSize); err != nil {
		return nil, err
	}
	needed := databaseSize
	if m.Files == "included" {
		needed += treeSize(s.cfg.StorageLocalPath)
	}
	if free, _, err := s.diskSpace(s.cfg.BackupPath); err == nil && free < needed+spareRoom {
		return nil, &Problem{
			What: fmt.Sprintf("not enough room for a backup: it may need %s and %s is free", humanBytes(needed+spareRoom), humanBytes(free)),
			Fix:  "Free some disk space, move old files out of the backups folder, or keep fewer with BACKUP_KEEP in .env.",
		}
	}

	// The dump and the row counts read the same moment, so they agree even
	// while people use the server.
	tx, err := conn.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return nil, err
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	var snapshot string
	if err := tx.QueryRow(ctx, "SELECT pg_export_snapshot()").Scan(&snapshot); err != nil {
		return nil, fmt.Errorf("hold a moment of the database: %w", err)
	}
	if m.SchemaVersion, err = schemaVersionTx(ctx, tx); err != nil {
		return nil, err
	}
	if m.Rows, err = countRows(ctx, tx); err != nil {
		return nil, err
	}

	name := backupPrefix + m.CreatedAt.Format(backupTime) + "-" + reason + backupSuffix
	partial := filepath.Join(s.cfg.BackupPath, "."+name+".partial")
	dump := filepath.Join(s.cfg.BackupPath, "."+name+".dump")
	defer func() { _ = os.Remove(partial); _ = os.Remove(dump) }()
	cmd, err := pgCommand(ctx, s.cfg.DatabaseURL, "pg_dump", "--format=custom", "--no-owner", "--no-acl",
		"--snapshot="+snapshot, "--file="+dump)
	if err != nil {
		return nil, err
	}
	if out, err := cmd.CombinedOutput(); err != nil {
		return nil, pgToolProblem("pg_dump", out, err)
	}

	if err := s.writeArchive(partial, dump, m); err != nil {
		if errors.Is(err, fs.ErrPermission) {
			return nil, s.unwritable(err)
		}
		return nil, fmt.Errorf("write the backup: %w", err)
	}
	final := filepath.Join(s.cfg.BackupPath, name)
	if err := os.Rename(partial, final); err != nil {
		return nil, err
	}
	fi, err := os.Stat(final)
	if err != nil {
		return nil, err
	}
	return &Backup{Path: final, Size: fi.Size(), Manifest: m}, nil
}

func (s *Server) filesPlan(reason string) string {
	switch {
	case s.cfg.S3BucketName != "":
		return "s3"
	case reason == ReasonBeforeUpdate || s.cfg.StorageLocalPath == "":
		// An update changes the database only.
		return "left-out"
	default:
		return "included"
	}
}

func (s *Server) writeArchive(path, dump string, m Manifest) (err error) {
	out, err := os.OpenFile(path, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, out.Close()) }()
	tw := tar.NewWriter(out)
	manifest, err := json.MarshalIndent(m, "", "  ")
	if err != nil {
		return err
	}
	if err := addBytes(tw, "manifest.json", manifest, m.CreatedAt); err != nil {
		return err
	}
	if err := addBytes(tw, keysFile, []byte(formatKeys(currentKeys())), m.CreatedAt); err != nil {
		return err
	}
	sum := sha256.New()
	if _, err := addFile(tw, dump, "database.dump", sum); err != nil {
		return err
	}
	end := backupEnd{DatabaseSHA256: hex.EncodeToString(sum.Sum(nil))}
	if m.Files == "included" {
		root := s.cfg.StorageLocalPath
		err := filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
			if errors.Is(err, fs.ErrNotExist) {
				return nil // deleted while this ran
			}
			if err != nil {
				return err
			}
			rel, relErr := filepath.Rel(root, p)
			if relErr != nil {
				return relErr
			}
			if d.IsDir() {
				if rel == "tmp" {
					return filepath.SkipDir // uploads under way
				}
				return nil
			}
			if !d.Type().IsRegular() {
				return nil
			}
			n, err := addFile(tw, p, "files/"+filepath.ToSlash(rel), io.Discard)
			if errors.Is(err, fs.ErrNotExist) {
				return nil
			}
			if err != nil {
				return err
			}
			end.Files++
			end.FileBytes += n
			return nil
		})
		if err != nil {
			return err
		}
	}
	last, err := json.Marshal(end)
	if err != nil {
		return err
	}
	if err := addBytes(tw, "end.json", last, m.CreatedAt); err != nil {
		return err
	}
	if err := tw.Close(); err != nil {
		return err
	}
	return out.Sync()
}

func addBytes(tw *tar.Writer, name string, data []byte, at time.Time) error {
	if err := tw.WriteHeader(&tar.Header{Name: name, Mode: 0o600, Size: int64(len(data)), ModTime: at}); err != nil {
		return err
	}
	_, err := tw.Write(data)
	return err
}

func addFile(tw *tar.Writer, path, name string, also io.Writer) (int64, error) {
	f, err := os.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	fi, err := f.Stat()
	if err != nil {
		return 0, err
	}
	if err := tw.WriteHeader(&tar.Header{Name: name, Mode: 0o600, Size: fi.Size(), ModTime: fi.ModTime()}); err != nil {
		return 0, err
	}
	return io.Copy(io.MultiWriter(tw, also), io.LimitReader(f, fi.Size()))
}

// Backups lists the whole backups in the folder, newest first. A file that
// does not read as one is left out.
func (s *Server) Backups() ([]Backup, error) {
	if !s.BackupsOn() {
		return nil, errNoBackupPath
	}
	entries, err := os.ReadDir(s.cfg.BackupPath)
	if err != nil {
		return nil, s.unwritable(err)
	}
	var found []Backup
	for _, e := range entries {
		if !strings.HasPrefix(e.Name(), backupPrefix) || !strings.HasSuffix(e.Name(), backupSuffix) {
			continue
		}
		b, err := OpenBackup(filepath.Join(s.cfg.BackupPath, e.Name()))
		if err != nil {
			continue
		}
		found = append(found, *b)
	}
	sort.Slice(found, func(i, j int) bool {
		return found[i].Manifest.CreatedAt.After(found[j].Manifest.CreatedAt)
	})
	return found, nil
}

// OpenBackup reads what a backup says it is.
func OpenBackup(path string) (*Backup, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	fi, err := f.Stat()
	if err != nil {
		return nil, err
	}
	b := &Backup{Path: path, Size: fi.Size()}
	tr := tar.NewReader(f)
	h, err := tr.Next()
	if err != nil || h.Name != "manifest.json" {
		return nil, &Problem{
			What: filepath.Base(path) + " is not a mitlist backup",
			Fix:  "Pick a file named mitlist-<date>-<reason>.tar from the backups folder.",
		}
	}
	if err := json.NewDecoder(io.LimitReader(tr, 1<<20)).Decode(&b.Manifest); err != nil {
		return nil, fmt.Errorf("read the backup's description: %w", err)
	}
	return b, nil
}

// prune keeps the newest BACKUP_KEEP daily backups and the last few made
// before an update or a restore. One a person asked for is never deleted.
func (s *Server) prune() {
	all, err := s.Backups()
	if err != nil {
		return
	}
	keep := map[string]int{
		ReasonDaily: max(s.cfg.BackupKeep, 1), ReasonBeforeUpdate: keepSafety, ReasonBeforeRestore: keepSafety,
	}
	for _, b := range all {
		left, limited := keep[b.Manifest.Reason]
		if !limited {
			continue
		}
		if left == 0 {
			_ = os.Remove(b.Path)
			continue
		}
		keep[b.Manifest.Reason] = left - 1
	}
}

const failureFile = ".last-failure.json"

type backupFailure struct {
	At   time.Time `json:"at"`
	What string    `json:"what"`
	Fix  string    `json:"fix"`
}

// noteOutcome remembers why the last backup failed, for the status page.
func (s *Server) noteOutcome(err error) {
	path := filepath.Join(s.cfg.BackupPath, failureFile)
	if err == nil {
		_ = os.Remove(path)
		return
	}
	if errors.Is(err, errBackupBusy) || errors.Is(err, context.Canceled) {
		return
	}
	f := backupFailure{At: s.now().UTC(), What: err.Error()}
	var p *Problem
	if errors.As(err, &p) {
		f.What, f.Fix = p.What, p.Fix
	}
	if data, err := json.Marshal(f); err == nil {
		_ = os.WriteFile(path, data, 0o600)
	}
}

func (s *Server) lastFailure() *backupFailure {
	data, err := os.ReadFile(filepath.Join(s.cfg.BackupPath, failureFile))
	if err != nil {
		return nil
	}
	f := &backupFailure{}
	if json.Unmarshal(data, f) != nil {
		return nil
	}
	return f
}

// BackUpBeforeUpdate makes a backup when this version is about to change a
// database that is in use. The version before this one cannot read a changed
// database, so this file is the way back.
func (s *Server) BackUpBeforeUpdate(ctx context.Context) (*Backup, error) {
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return nil, fmt.Errorf("connect to the database: %w", err)
	}
	defer conn.Close(context.Background())
	at, err := schemaVersion(ctx, conn)
	if err != nil {
		return nil, err
	}
	newest, err := db.NewestMigration()
	if err != nil {
		return nil, err
	}
	if at > newest {
		return nil, &DatabaseNewerError{Database: at, Server: newest}
	}
	if at == 0 || at == newest || !s.BackupsOn() || !s.cfg.BackupBeforeUpdate {
		return nil, nil
	}
	var used bool
	if err := conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM users)").Scan(&used); err != nil || !used {
		return nil, err
	}
	return s.MakeBackup(ctx, ReasonBeforeUpdate)
}

// DatabaseNewerError: a newer mitlist has used this database, which this one
// cannot read.
type DatabaseNewerError struct{ Database, Server int }

func (e *DatabaseNewerError) Error() string {
	return fmt.Sprintf("the database is at step %d and this version knows steps up to %d", e.Database, e.Server)
}

// RunDailyBackups makes a backup once a day, at half past three in the
// server's time zone, or as soon as the server is on again if it slept
// through that. It returns when ctx ends.
func (s *Server) RunDailyBackups(ctx context.Context, report func(*Backup, error)) {
	if !s.BackupsOn() || !s.cfg.BackupDaily {
		return
	}
	wait := 5 * time.Minute
	for {
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		}
		wait = 10 * time.Minute
		if !s.dailyDue(ctx) {
			continue
		}
		b, err := s.MakeBackup(ctx, ReasonDaily)
		report(b, err)
		if err != nil {
			wait = time.Hour
		}
	}
}

func (s *Server) dailyDue(ctx context.Context) bool {
	all, err := s.Backups()
	if err != nil {
		return true // MakeBackup says and records why
	}
	due := lastBackupTime(s.now())
	for _, b := range all {
		if b.Manifest.Reason == ReasonDaily {
			return b.Manifest.CreatedAt.Before(due)
		}
	}
	// The first one waits until there is something to keep.
	conn, err := pgx.Connect(ctx, s.cfg.DatabaseURL)
	if err != nil {
		return false
	}
	defer conn.Close(context.Background())
	var used bool
	return conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM users)").Scan(&used) == nil && used
}

// lastBackupTime is the most recent half past three at or before now.
func lastBackupTime(now time.Time) time.Time {
	at := time.Date(now.Year(), now.Month(), now.Day(), 3, 30, 0, 0, now.Location())
	if at.After(now) {
		at = at.AddDate(0, 0, -1)
	}
	return at
}

func treeSize(dir string) int64 {
	var total int64
	_ = filepath.WalkDir(dir, func(_ string, d fs.DirEntry, err error) error {
		if err == nil && d.Type().IsRegular() {
			if fi, err := d.Info(); err == nil {
				total += fi.Size()
			}
		}
		return nil
	})
	return total
}

func humanBytes(n int64) string {
	switch {
	case n >= 10<<30:
		return fmt.Sprintf("%d GB", n>>30)
	case n >= 1<<30:
		return fmt.Sprintf("%.1f GB", float64(n)/(1<<30))
	case n >= 10<<20:
		return fmt.Sprintf("%d MB", n>>20)
	case n >= 1<<20:
		return fmt.Sprintf("%.1f MB", float64(n)/(1<<20))
	default:
		return fmt.Sprintf("%d KB", (n+1023)>>10)
	}
}

// pgToolProblem says what one of PostgreSQL's tools complained about.
func pgToolProblem(tool string, out []byte, err error) error {
	text := strings.TrimSpace(string(out))
	if strings.Contains(text, "server version mismatch") {
		return &Problem{
			What: "the database is a newer PostgreSQL than this image can back up",
			Fix:  "Back it up with its own pg_dump, or use the PostgreSQL 16 the compose file brings. Everything else keeps working.",
			Err:  errors.New(text),
		}
	}
	if strings.Contains(text, "No space left on device") {
		return &Problem{What: "the disk filled up", Fix: "Free some disk space, then try again.", Err: errors.New(text)}
	}
	if text == "" {
		return fmt.Errorf("%s: %w", tool, err)
	}
	return fmt.Errorf("%s: %s", tool, text)
}
