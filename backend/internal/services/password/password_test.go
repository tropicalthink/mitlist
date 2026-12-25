package password

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// A rush of sign-ins waits for its turn at half the cores and leaves the rest
// to everyone who is already in.
func TestPasswordsTakeTurns(t *testing.T) {
	s := New()
	hash, err := s.Hash("Password123!")
	require.NoError(t, err)

	for range cap(hashing) {
		hashing <- struct{}{}
	}
	right := make(chan bool)
	go func() { right <- s.Compare(hash, "Password123!") }()
	select {
	case <-right:
		t.Fatal("a password was worked on while every slot was taken")
	case <-time.After(50 * time.Millisecond):
	}
	for range cap(hashing) {
		<-hashing
	}
	require.True(t, <-right)
	require.False(t, s.Compare(hash, "wrong"))
	require.Empty(t, hashing, "a slot was not given back")
}
