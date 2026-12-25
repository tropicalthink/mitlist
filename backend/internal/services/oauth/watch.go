package oauth

import (
	"context"
	"errors"
	"net/http"
	"time"

	"golang.org/x/oauth2"

	"github.com/mitlist-app/mitlist/internal/watch"
)

const (
	checkEvery = time.Hour
	// answerIn bounds each request to a provider: the person stands before a
	// blank page meanwhile.
	answerIn = 10 * time.Second
)

// bounded is a context whose requests end after answerIn.
func bounded() context.Context {
	return context.WithValue(context.Background(), oauth2.HTTPClient, &http.Client{Timeout: answerIn})
}

// exchanged marks why a provider gave no token for a code. Its "invalid
// grant" is about that one code, used twice or too late.
func exchanged(err error) error {
	var answered *oauth2.RetrieveError
	if !errors.As(err, &answered) {
		return err
	}
	switch {
	case answered.ErrorCode == "invalid_client", answered.ErrorCode == "unauthorized_client", answered.ErrorCode == "deleted_client":
		return watch.As(watch.Credentials, err)
	case answered.ErrorCode == "invalid_grant":
		return watch.As(watch.Recipient, err)
	case answered.ErrorCode == "redirect_uri_mismatch":
		return watch.As(watch.Permission, err)
	case answered.Response != nil:
		return watch.As(watch.HTTPKind(answered.Response.StatusCode), err)
	}
	return err
}

// Watch asks Google and Apple, now and then, to exchange a code that never
// was: they look at our key first, so "no such code" means the key is good.
func (c *GoogleClient) Watch() {
	if c.Configured() {
		watch.Here().InUse(watch.SignInGoogle, checkEvery, func(context.Context) error { return asked(c.exchange("watch")) })
	}
}

func (c *AppleClient) Watch() {
	if c.Configured() {
		watch.Here().InUse(watch.SignInApple, checkEvery, func(context.Context) error { return asked(c.exchange("watch")) })
	}
}

func asked(_ *oauth2.Token, err error) error {
	if err != nil && watch.KindOf(err) == watch.Recipient {
		return nil
	}
	return err
}
