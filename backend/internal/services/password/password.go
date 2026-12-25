package password

import (
	"runtime"

	"golang.org/x/crypto/bcrypt"
)

const bcryptCost = 12

// hashing holds one slot for each password that may be worked on at once,
// half the cores: a hash takes a core for a quarter of a second, a whole one
// on a Raspberry Pi, and a rush of sign-ins would otherwise stop everyone
// else's lists for as long as it lasts.
var hashing = make(chan struct{}, max(1, runtime.GOMAXPROCS(0)/2))

// Service provides password hashing and verification.
type Service struct{}

// New creates a password hashing service.
func New() *Service {
	return &Service{}
}

// Hash returns a bcrypt hash for password using the application cost.
func (s *Service) Hash(password string) (string, error) {
	hashing <- struct{}{}
	defer func() { <-hashing }()
	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcryptCost)
	if err != nil {
		return "", err
	}
	return string(hash), nil
}

// Compare reports whether password matches hash.
func (s *Service) Compare(hash, password string) bool {
	hashing <- struct{}{}
	defer func() { <-hashing }()
	return bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)) == nil
}
