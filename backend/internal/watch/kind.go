package watch

import (
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
)

// Kind says why a service did not do its part, in the only detail that
// matters to whoever fixes it.
type Kind string

const (
	// Credentials: it does not know us. The key, secret or token is wrong,
	// was replaced or ran out. Nothing but a new one helps.
	Credentials Kind = "credentials"
	// Permission: it knows us and will not let us do this one thing.
	Permission Kind = "permission"
	// Paused: our account there may not be used now (sending switched off).
	Paused Kind = "paused"
	// Quota: too much for now, or for today.
	Quota Kind = "quota"
	// Unreachable: no answer, or an answer that it is broken itself.
	Unreachable Kind = "unreachable"
	// Refused: it answered and said no, for a reason not told apart here.
	Refused Kind = "refused"
	// Recipient: only this one address, phone or link. The service is well.
	Recipient Kind = "recipient"
	// Failed: work of our own that did not get done (a job, a backup).
	Failed Kind = "failed"
	// Missing: work of our own that has not run when it should have.
	Missing Kind = "missing"
	// Full: there is hardly any room left for it.
	Full Kind = "full"
	// Nobody: people try and none gets through (a gate).
	Nobody Kind = "nobody"
	// Silent: nobody even tries any more, where people always did (a gate).
	Silent Kind = "silent"
)

// needs is how many failures in a row of a kind make a service count as
// down. One lost answer is no outage; a refused key is nearly one, and the
// check that follows a first failure within seconds settles it.
func (k Kind) needs() int {
	switch k {
	case Unreachable:
		return 3
	case Refused:
		return 5
	default:
		return 2
	}
}

// shared reports whether a failure of this kind is every server's: they all
// use the same key, account and allowance, but each has its own network.
func (k Kind) shared() bool {
	return k == Credentials || k == Permission || k == Paused || k == Quota
}

type kinded struct {
	kind Kind
	err  error
}

func (e *kinded) Error() string { return e.err.Error() }
func (e *kinded) Unwrap() error { return e.err }

// As marks err as being of a kind; KindOf reads it back.
func As(kind Kind, err error) error {
	if err == nil {
		return nil
	}
	return &kinded{kind: kind, err: err}
}

// ErrNoNews is what a check answers when it could not tell either way.
var ErrNoNews = errors.New("the check could not tell")

// ErrKeyKnown is what a check answers when the service knows our key and
// will not tell this key more: it ends an outage about the key or the way
// there, not one about the account (paused, no allowance left).
var ErrKeyKnown = errors.New("the key is known; nothing more could be read")

// unseen reports whether a check that went well says nothing about a
// failure of this kind.
func (k Kind) unseen(keyOnly bool) bool {
	return k == Permission || k == Refused || keyOnly && (k == Paused || k == Quota)
}

// KindOf is the kind of a failure: the one As gave it, else what the error
// itself says.
func KindOf(err error) Kind {
	var k *kinded
	if errors.As(err, &k) {
		return k.kind
	}
	// An AWS answer (SES, S3 and what speaks its language).
	var api interface {
		ErrorCode() string
		ErrorMessage() string
	}
	if errors.As(err, &api) {
		return awsKind(api.ErrorCode(), api.ErrorMessage())
	}
	var netErr net.Error
	var opErr *net.OpError
	if errors.As(err, &netErr) || errors.As(err, &opErr) ||
		errors.Is(err, context.DeadlineExceeded) || errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
		return Unreachable
	}
	return Refused
}

func awsKind(code, message string) Kind {
	switch code {
	case "UnrecognizedClientException", "InvalidClientTokenId", "InvalidAccessKeyId", "SignatureDoesNotMatch",
		"InvalidSignatureException", "IncompleteSignature", "ExpiredToken", "ExpiredTokenException",
		"MissingAuthenticationToken", "MissingAuthenticationTokenException", "Unauthorized",
		"NotSignedUp", "OptInRequired", "InvalidToken", "RequestExpired", "RequestTimeTooSkewed":
		return Credentials
	case "AccessDenied", "AccessDeniedException", "NoSuchBucket", "NotFoundException":
		return Permission
	case "AccountSuspendedException", "SendingPausedException", "AllAccessDisabled", "AccountProblem":
		return Paused
	case "TooManyRequestsException", "Throttling", "ThrottlingException", "LimitExceededException", "SlowDown",
		"RequestLimitExceeded", "QuotaExceeded":
		return Quota
	case "ServiceUnavailable", "ServiceUnavailableException", "InternalServiceErrorException", "InternalError",
		"InternalFailure", "InternalServerError":
		return Unreachable
	case "NotFound", "NoSuchKey":
		return Recipient
	case "BadRequestException":
		m := strings.ToLower(message)
		if strings.Contains(m, "address") || strings.Contains(m, "recipient") || strings.Contains(m, "domain contains") {
			return Recipient
		}
	}
	return Refused
}

// HTTPKind is the kind a plain HTTP status stands for.
func HTTPKind(status int) Kind {
	switch {
	case status == http.StatusUnauthorized:
		return Credentials
	case status == http.StatusForbidden:
		return Permission
	case status == http.StatusTooManyRequests, status == http.StatusPaymentRequired:
		return Quota
	case status == http.StatusRequestTimeout, status >= 500:
		return Unreachable
	default:
		return Refused
	}
}
