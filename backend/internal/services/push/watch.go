package push

import (
	"context"
	"crypto/ecdh"
	"encoding/base64"
	"errors"
	"net/http"
	"strings"
	"time"

	"golang.org/x/oauth2"

	"github.com/mitlist-app/mitlist/internal/watch"
)

const checkEvery = 30 * time.Minute

// watched says how a push service took one push: an install that is gone is
// that phone's affair, not the service's.
func watched(s watch.Service, err error) error {
	news := err
	if errors.Is(err, ErrDeviceUnregistered) || errors.Is(err, ErrAPNSUnregistered) {
		news = watch.As(watch.Recipient, err)
	}
	watch.Note(s, news)
	return err
}

// tokenKind reads why Google gave no access token for the service account.
func tokenKind(err error) error {
	var answered *oauth2.RetrieveError
	if errors.As(err, &answered) && answered.Response != nil && answered.Response.StatusCode < http.StatusInternalServerError {
		return watch.As(watch.Credentials, err)
	}
	return watch.As(watch.Unreachable, err)
}

// Watch has the service account exchanged for a token now and then. Nothing
// is pushed.
func (c *FCMClient) Watch() {
	watch.Here().InUse(watch.PushFCM, checkEvery, func(ctx context.Context) error {
		creds, err := c.credentials(ctx)
		if err != nil {
			return watch.As(watch.Credentials, err)
		}
		if _, err := creds.TokenSource.Token(); err != nil {
			return tokenKind(err)
		}
		return nil
	})
}

// Watch asks Apple to push to a device that cannot exist: it looks at our
// key first, so "no such device" means the key is good.
func (c *APNSClient) Watch() {
	watch.Here().InUse(watch.PushAPNs, checkEvery, func(ctx context.Context) error {
		err := c.push(ctx, strings.Repeat("0", 64))
		if errors.Is(err, ErrAPNSUnregistered) {
			return nil
		}
		return err
	})
}

// Watch checks that the two halves of the web push key belong together;
// every browser refuses a pair that does not.
func (s *Service) Watch() {
	if s.cfg.VapidPrivateKey == "" {
		return
	}
	watch.Here().InUse(watch.PushWeb, 24*time.Hour, func(context.Context) error {
		if !vapidPairs(s.cfg.VapidPublicKey, s.cfg.VapidPrivateKey) {
			return watch.As(watch.Credentials, errors.New("VAPID_PUBLIC_KEY and VAPID_PRIVATE_KEY do not belong together"))
		}
		return nil
	})
}

func vapidPairs(public, private string) bool {
	decode := func(s string) []byte {
		b, err := base64.RawURLEncoding.DecodeString(strings.TrimRight(strings.NewReplacer("+", "-", "/", "_").Replace(s), "="))
		if err != nil {
			return nil
		}
		return b
	}
	key, err := ecdh.P256().NewPrivateKey(decode(private))
	return err == nil && string(key.PublicKey().Bytes()) == string(decode(public))
}
