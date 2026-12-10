package pushrelay

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// errStoreFull refuses a new instance once maxInstances are registered.
var errStoreFull = errors.New("pushrelay: instance store is full")

type instanceRecord struct {
	PublicKey string    `json:"public_key"`
	CreatedAt time.Time `json:"created_at"`
}

// store keeps the registered instances (id and public key, nothing else)
// in one JSON file, rewritten atomically when an instance is added.
type store struct {
	path string
	max  int

	mu        sync.RWMutex
	instances map[string]instanceRecord
	keys      map[string]ed25519.PublicKey
}

func openStore(dir string, max int) (*store, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	s := &store{
		path:      filepath.Join(dir, "instances.json"),
		max:       max,
		instances: map[string]instanceRecord{},
		keys:      map[string]ed25519.PublicKey{},
	}
	raw, err := os.ReadFile(s.path)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(raw, &s.instances); err != nil {
		return nil, err
	}
	for id, rec := range s.instances {
		pub, err := base64.RawURLEncoding.DecodeString(rec.PublicKey)
		if err != nil || len(pub) != ed25519.PublicKeySize {
			return nil, errors.New("pushrelay: instances.json holds a malformed key")
		}
		s.keys[id] = pub
	}
	return s, nil
}

func (s *store) key(id string) (ed25519.PublicKey, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	pub, ok := s.keys[id]
	return pub, ok
}

func (s *store) count() int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.keys)
}

// register adds pub and returns its id; added is false when it was known.
func (s *store) register(pub ed25519.PublicKey, now time.Time) (id string, added bool, err error) {
	id = InstanceID(pub)
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.keys[id]; ok {
		return id, false, nil
	}
	if s.max > 0 && len(s.keys) >= s.max {
		return "", false, errStoreFull
	}
	s.instances[id] = instanceRecord{PublicKey: base64.RawURLEncoding.EncodeToString(pub), CreatedAt: now.UTC()}
	if err := s.save(); err != nil {
		delete(s.instances, id)
		return "", false, err
	}
	s.keys[id] = pub
	return id, true, nil
}

func (s *store) save() error {
	raw, err := json.MarshalIndent(s.instances, "", "  ")
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(s.path), "instances-*.json")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	if _, err := tmp.Write(raw); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), s.path)
}
