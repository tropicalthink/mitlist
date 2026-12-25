package mail

import (
	"context"
	"errors"
	"net/textproto"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/service/sesv2"
	"github.com/aws/aws-sdk-go-v2/service/sesv2/types"
	"github.com/aws/smithy-go"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

var refusedKey = &smithy.GenericAPIError{Code: "UnrecognizedClientException", Message: "The security token included in the request is invalid."}

// accountSES is an SES that also answers about the account.
type accountSES struct {
	fakeSES
	account    *sesv2.GetAccountOutput
	accountErr error
}

func (f *accountSES) GetAccount(context.Context, *sesv2.GetAccountInput, ...func(*sesv2.Options)) (*sesv2.GetAccountOutput, error) {
	return f.account, f.accountErr
}

func watched(t *testing.T, cfg *config.Config, ses sesAPI) (*Service, *watch.Board) {
	t.Helper()
	s := newTestService(t, cfg, ses)
	b := watch.NewBoard()
	s.WatchOn(b)
	return s, b
}

func TestARefusedSESKeyIsKnownAndNoRelayWithoutCredentialsIsTried(t *testing.T) {
	s, _ := watched(t, hostedDefaults(&config.Config{SESRegion: "eu-central-1"}), &fakeSES{err: refusedKey})
	s.smtpSend = func(p smtpProvider, _ string, _ []string, _ []byte) error {
		t.Errorf("tried %s, which has no credentials", p.name)
		return nil
	}
	require.False(t, s.Down())
	err := s.SendHTML("user@example.com", "Verify", "<p>h</p>", "t")
	require.Equal(t, watch.Credentials, watch.KindOf(err))
	_ = s.SendHTML("user@example.com", "Verify", "<p>h</p>", "t")
	require.True(t, s.Down())
}

func TestAProviderThatIsDownIsTriedLast(t *testing.T) {
	ses := &fakeSES{err: refusedKey}
	s, _ := watched(t, hostedDefaults(&config.Config{SESRegion: "eu-central-1", BrevoSMTPUser: "u", BrevoSMTPPass: "p"}), ses)
	sent := 0
	s.smtpSend = func(smtpProvider, string, []string, []byte) error { sent++; return nil }
	for range 5 {
		require.NoError(t, s.SendHTML("user@example.com", "Verify", "<p>h</p>", "t"))
	}
	require.Equal(t, 5, sent, "every mail went out by the other provider")
	require.Equal(t, 2, ses.calls, "and once SES is known to be down nobody waits for it first")
	require.False(t, s.Down())
}

func TestAnAddressThatDoesNotExistIsNotTheProvidersFault(t *testing.T) {
	s, b := watched(t, &config.Config{SMTPHost: "mail.example.org", SMTPPort: 587}, nil)
	s.smtpSend = func(smtpProvider, string, []string, []byte) error {
		return &textproto.Error{Code: 550, Msg: "5.1.1 <user@example.com>: no such user"}
	}
	for range 10 {
		err := s.SendHTML("user@example.com", "Verify", "<p>h</p>", "t")
		require.Equal(t, watch.Recipient, watch.KindOf(err))
		require.NotContains(t, err.Error(), "user@example.com")
	}
	err := s.SendHTMLWithHeadersOnce("user@example.com", "Tip", "<p>h</p>", "t", nil)
	require.Equal(t, watch.Recipient, watch.KindOf(err))
	require.NotContains(t, err.Error(), "user@example.com", "the jobs store what went wrong")
	require.False(t, b.Down(watch.MailSMTP))
}

func TestTheSESCheckSendsNothing(t *testing.T) {
	ses := &accountSES{account: &sesv2.GetAccountOutput{SendingEnabled: true, SendQuota: &types.SendQuota{Max24HourSend: 200, SentLast24Hours: 3}}}
	s := newTestService(t, &config.Config{SESRegion: "eu-central-1"}, ses)
	ctx := context.Background()
	require.NoError(t, s.checkSES(ctx))
	ses.account.SendQuota.SentLast24Hours = 200
	require.Equal(t, watch.Quota, watch.KindOf(s.checkSES(ctx)))
	ses.account.SendingEnabled = false
	require.Equal(t, watch.Paused, watch.KindOf(s.checkSES(ctx)))
	ses.accountErr = refusedKey
	require.Equal(t, watch.Credentials, watch.KindOf(s.checkSES(ctx)))
	ses.accountErr = &smithy.GenericAPIError{Code: "AccessDeniedException", Message: "not authorized to perform ses:GetAccount"}
	require.ErrorIs(t, s.checkSES(ctx), watch.ErrKeyKnown, "a key that may only send is a key SES knows")
	for _, code := range []string{"UnrecognizedClientException", "InvalidClientTokenId", "SignatureDoesNotMatch"} {
		ses.accountErr = &smithy.GenericAPIError{Code: code}
		require.Equal(t, watch.Credentials, watch.KindOf(s.checkSES(ctx)), code)
	}
	require.Zero(t, ses.calls)
}

// A server that stalls holds a mail up for less than a minute.
func TestSMTPSessionsEnd(t *testing.T) {
	require.LessOrEqual(t, smtpDialTimeout+smtpSessionTimeout, time.Minute)
	require.Equal(t, watch.Credentials, smtpKind(errors.Join(&textproto.Error{Code: 535, Msg: "5.7.8 no"})))
}
