// Package selfhost is what a self-hosted mitlist needs beyond serving the
// app: it makes its own keys, backs itself up, says what is wrong and what
// fixes it, and tells whether a newer version exists. All of it is off
// unless the self-host compose files turn it on, so the hosted service is
// not affected.
package selfhost

import (
	"bufio"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	webpush "github.com/SherClockHolmes/webpush-go"
	"github.com/joho/godotenv"
)

// keyNames are the secrets a server can make for itself, in the order the
// key file lists them.
var keyNames = []string{"SECRET_KEY", "SESSION_SECRET_KEY", "VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY"}

const keysFile = "keys.env"

// PrepareEnv gets the environment ready for config.Load. With KEYS_PATH set
// (the self-host compose files set it), a secret that .env leaves empty is
// read from the key file there, or made and kept there, so nobody has to
// invent one. A value in .env always wins. It reports the names it made.
func PrepareEnv() (made []string, err error) {
	_ = godotenv.Load()
	if url := os.Getenv("FRONTEND_URL"); os.Getenv("VAPID_SUBJECT") == "" && os.Getenv("KEYS_PATH") != "" &&
		strings.HasPrefix(url, "https://") {
		_ = os.Setenv("VAPID_SUBJECT", url)
	}
	dir := os.Getenv("KEYS_PATH")
	if dir == "" {
		return nil, nil
	}
	return ensureKeys(dir)
}

func ensureKeys(dir string) (made []string, err error) {
	kept, err := readKeys(filepath.Join(dir, keysFile))
	if err != nil {
		return nil, err
	}
	// The web push keys are a pair: half of one is worth nothing.
	fromEnv := func(name string) bool {
		if strings.HasPrefix(name, "VAPID_") {
			return os.Getenv("VAPID_PUBLIC_KEY") != "" && os.Getenv("VAPID_PRIVATE_KEY") != ""
		}
		return os.Getenv(name) != ""
	}
	var vapidPrivate, vapidPublic string
	for _, name := range keyNames {
		if fromEnv(name) {
			continue
		}
		if kept[name] == "" {
			switch name {
			case "VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY":
				if vapidPrivate == "" {
					if vapidPrivate, vapidPublic, err = webpush.GenerateVAPIDKeys(); err != nil {
						return nil, fmt.Errorf("make web push keys: %w", err)
					}
				}
				kept["VAPID_PUBLIC_KEY"], kept["VAPID_PRIVATE_KEY"] = vapidPublic, vapidPrivate
			default:
				raw := make([]byte, 32)
				if _, err := rand.Read(raw); err != nil {
					return nil, err
				}
				kept[name] = hex.EncodeToString(raw)
			}
			made = append(made, name)
		}
	}
	if len(made) > 0 {
		if err := writeKeys(dir, kept); err != nil {
			return nil, err
		}
	}
	for _, name := range keyNames {
		if !fromEnv(name) {
			if err := os.Setenv(name, kept[name]); err != nil {
				return nil, err
			}
		}
	}
	return made, nil
}

// currentKeys are the secrets in use, for a backup to carry.
func currentKeys() map[string]string {
	keys := map[string]string{}
	for _, name := range keyNames {
		if v := os.Getenv(name); v != "" {
			keys[name] = v
		}
	}
	return keys
}

func readKeys(path string) (map[string]string, error) {
	keys := map[string]string{}
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return keys, nil
	}
	if err != nil {
		return nil, fmt.Errorf("read the key file: %w", err)
	}
	return parseKeys(string(data)), nil
}

// parseKeys reads NAME=value lines, keeping only names this package writes.
func parseKeys(text string) map[string]string {
	keys := map[string]string{}
	lines := bufio.NewScanner(strings.NewReader(text))
	for lines.Scan() {
		name, value, ok := strings.Cut(strings.TrimSpace(lines.Text()), "=")
		if !ok || value == "" {
			continue
		}
		for _, known := range keyNames {
			if name == known {
				keys[name] = value
			}
		}
	}
	return keys
}

func formatKeys(keys map[string]string) string {
	var b strings.Builder
	b.WriteString("# Made by mitlist. Whoever has this file can sign in as anyone on this server.\n")
	for _, name := range keyNames {
		if keys[name] != "" {
			fmt.Fprintf(&b, "%s=%s\n", name, keys[name])
		}
	}
	return b.String()
}

func writeKeys(dir string, keys map[string]string) error {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return fmt.Errorf("make the key folder: %w", err)
	}
	tmp := filepath.Join(dir, keysFile+".new")
	if err := os.WriteFile(tmp, []byte(formatKeys(keys)), 0o600); err != nil {
		return fmt.Errorf("write the key file: %w", err)
	}
	if err := os.Rename(tmp, filepath.Join(dir, keysFile)); err != nil {
		return fmt.Errorf("write the key file: %w", err)
	}
	return nil
}
