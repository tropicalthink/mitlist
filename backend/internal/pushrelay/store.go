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
	// LastPushAt is when a provider last accepted a push from it.
	LastPushAt time.Time `json:"last_push_at,omitzero"`
}

// store keeps the registered instances (id, public key, when it registered
// and last delivered a push) in one JSON file, rewritten atomically when an
// instance is added or forgotten and at most once per sweep for pushes.
// An instance is forgotten once idle: ttl.Used after its last delivered
// push, ttl.Unused after registering when it never delivered one. A
// forgotten instance's server registers again by itself on its next push.
type store struct {
	path string
	max  int
	ttl  idleTTL

	mu        sync.RWMutex
	instances map[string]instanceRecord
	keys      map[string]ed25519.PublicKey
	dirty     bool
}

// idleTTL is how long an instance stays without delivering a push; zero
// keeps it forever.
type idleTTL struct {
	Used, Unused time.Duration
}

func (t idleTTL) expired(rec instanceRecord, now time.Time) bool {
	if rec.LastPushAt.IsZero() {
		return t.Unused > 0 && now.Sub(rec.CreatedAt) > t.Unused
	}
	return t.Used > 0 && now.Sub(rec.LastPushAt) > t.Used
}

func openStore(dir string, max int, ttl idleTTL, now time.Time) (*store, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	s := &store{
		path:      filepath.Join(dir, "instances.json"),
		max:       max,
		ttl:       ttl,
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
	if err := s.maintain(now); err != nil {
		return nil, err
	}
	return s, nil
}

// key is the public key of a live instance.
func (s *store) key(id string, now time.Time) (ed25519.PublicKey, bool) {
	s.mu.RLock()
	pub, ok := s.keys[id]
	expired := ok && s.ttl.expired(s.instances[id], now)
	s.mu.RUnlock()
	if !expired {
		return pub, ok
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if rec, ok := s.instances[id]; ok && s.ttl.expired(rec, now) {
		s.forget(id)
		_ = s.save()
	}
	return nil, false
}

func (s *store) count() int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.keys)
}

// touched records a push a provider accepted; the file catches up at the
// next maintain.
func (s *store) touched(id string, now time.Time) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if rec, ok := s.instances[id]; ok {
		rec.LastPushAt = now.UTC()
		s.instances[id] = rec
		s.dirty = true
	}
}

// maintain forgets idle instances and writes what changed.
func (s *store) maintain(now time.Time) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.forgetIdle(now) == 0 && !s.dirty {
		return nil
	}
	return s.save()
}

func (s *store) forgetIdle(now time.Time) int {
	n := 0
	for id, rec := range s.instances {
		if s.ttl.expired(rec, now) {
			s.forget(id)
			n++
		}
	}
	return n
}

func (s *store) forget(id string) {
	delete(s.instances, id)
	delete(s.keys, id)
	s.dirty = true
}

// register adds pub and returns its id; added is false when it was known.
func (s *store) register(pub ed25519.PublicKey, now time.Time) (id string, added bool, err error) {
	id = InstanceID(pub)
	s.mu.Lock()
	defer s.mu.Unlock()
	if rec, ok := s.instances[id]; ok && !s.ttl.expired(rec, now) {
		return id, false, nil
	}
	s.forget(id)
	if s.max > 0 && len(s.keys) >= s.max && s.forgetIdle(now) == 0 {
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
	if err := os.Rename(tmp.Name(), s.path); err != nil {
		return err
	}
	s.dirty = false
	return nil
}
