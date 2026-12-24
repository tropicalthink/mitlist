package watch

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"time"

	"github.com/aws/smithy-go"
	"github.com/stretchr/testify/require"
)

// clock is a time a test moves by hand.
type clock struct{ t time.Time }

func (c *clock) now() time.Time       { return c.t }
func (c *clock) pass(d time.Duration) { c.t = c.t.Add(d) }
func newClock() *clock                { return &clock{t: time.Date(2026, 11, 10, 16, 20, 0, 0, time.UTC)} }
func boardAt(c *clock) *Board         { b := NewBoard(); b.now = c.now; return b }
func sesRefuses() error {
	return &smithy.GenericAPIError{Code: "UnrecognizedClientException", Message: "The security token included in the request is invalid."}
}

func TestARefusedKeyIsDownAtTheSecondNo(t *testing.T) {
	c := newClock()
	b := boardAt(c)
	err := fmt.Errorf("send via SES: %w", sesRefuses())
	b.Note(MailSES, err)
	require.False(t, b.Down(MailSES), "one failure is no outage")
	b.Note(MailSES, err)
	require.True(t, b.Down(MailSES))
	require.Equal(t, Credentials, b.Views()[0].Kind)
	b.Note(MailSES, nil)
	require.False(t, b.Down(MailSES), "one mail that went out ends it")
}

func TestOneBadAddressSaysNothingAboutTheService(t *testing.T) {
	b := boardAt(newClock())
	for range 20 {
		b.Note(MailSES, As(Recipient, errors.New("no such mailbox")))
	}
	require.False(t, b.Down(MailSES))
}

func TestABlipIsNoOutageButSilenceIs(t *testing.T) {
	c := newClock()
	b := boardAt(c)
	for range 10 {
		b.Note(PushFCM, context.DeadlineExceeded)
	}
	require.False(t, b.Down(PushFCM), "ten pushes to one household failing in the same second are one blip")
	c.pass(time.Minute)
	b.Note(PushFCM, context.DeadlineExceeded)
	require.True(t, b.Down(PushFCM))
}

func TestARequestGivenUpOnSaysNothing(t *testing.T) {
	b := boardAt(newClock())
	for range 10 {
		b.Note(FXRates, fmt.Errorf("get: %w", context.Canceled))
	}
	require.Zero(t, b.Views())
}

// A check that signs in proves the key, not that our mail is accepted.
func TestACheckDoesNotHideWhatItCannotSee(t *testing.T) {
	b := boardAt(newClock())
	for range 5 {
		b.Note(MailSES, &smithy.GenericAPIError{Code: "MessageRejected", Message: "sender not verified"})
	}
	require.True(t, b.Down(MailSES))
	b.note(MailSES, nil, true)
	require.True(t, b.Down(MailSES))
	b.Note(MailSES, nil)
	require.False(t, b.Down(MailSES))
}

func TestAFirstFailureIsLookedIntoWithinSeconds(t *testing.T) {
	c := newClock()
	b := boardAt(c)
	asked := make(chan struct{}, 10)
	b.InUse(MailSES, time.Hour, func(context.Context) error { asked <- struct{}{}; return sesRefuses() })
	wait := func() {
		t.Helper()
		b.look(context.Background())
		select {
		case <-asked:
		case <-time.After(2 * time.Second):
			t.Fatal("not asked")
		}
		require.Eventually(t, func() bool {
			b.mu.Lock()
			defer b.mu.Unlock()
			return !b.entries[MailSES].looking
		}, time.Second, time.Millisecond)
	}
	wait() // at start
	c.pass(20 * time.Second)
	wait()
	require.True(t, b.Down(MailSES), "nobody has mailed anything and it is known within a minute")
	c.pass(30 * time.Second)
	b.look(context.Background())
	require.Empty(t, asked, "while down it is asked once a minute, not more")
}

func TestACheckThatHangsHoldsNothingUp(t *testing.T) {
	c := newClock()
	b := boardAt(c)
	release := make(chan struct{})
	defer close(release)
	b.InUse(Storage, time.Hour, func(context.Context) error { <-release; return nil })
	done := make(chan struct{})
	go func() {
		b.look(context.Background())
		c.pass(2 * time.Hour)
		b.look(context.Background()) // still out: not asked a second time
		b.Note(Storage, nil)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("the board waited for a service that does not answer")
	}
}

func TestMailWorksWhileOneProviderDoes(t *testing.T) {
	b := boardAt(newClock())
	require.False(t, b.AllDown(Mail...), "no provider set up is another matter")
	b.InUse(MailSES, time.Hour, nil)
	b.InUse(MailSMTP, time.Hour, nil)
	b.Note(MailSES, sesRefuses())
	b.Note(MailSES, sesRefuses())
	require.False(t, b.AllDown(Mail...))
	b.Note(MailSMTP, As(Credentials, errors.New("535")))
	b.Note(MailSMTP, As(Credentials, errors.New("535")))
	require.True(t, b.AllDown(Mail...))
}
