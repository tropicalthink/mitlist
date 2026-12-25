package pushrelay

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ed25519"
	"crypto/hkdf"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services/push"
	"github.com/mitlist-app/mitlist/internal/watch"
)

const (
	instanceKeyInfo = "mitlist push relay instance v1"
	collapseKeyInfo = "mitlist push relay collapse v1"
)

// Client sends a self-hosted server's mobile pushes through the relay. It
// is that server's push.MobileSender and its WidgetKit sender.
//
// The instance key is derived from SECRET_KEY, so the server stores nothing
// and registers again by itself whenever the relay does not know it (a new
// SECRET_KEY is a new instance).
type Client struct {
	base     string
	priv     ed25519.PrivateKey
	instance string
	collapse []byte
	http     *http.Client
	now      func() time.Time

	mu         sync.Mutex
	registered bool
}

// NewClient returns a client for the relay at baseURL (PUSH_RELAY_URL).
func NewClient(baseURL, secret string) (*Client, error) {
	u, err := url.Parse(baseURL)
	if err != nil || u.Host == "" || (u.Scheme != "https" && u.Scheme != "http") {
		return nil, fmt.Errorf("pushrelay: %q is not an http(s) URL", baseURL)
	}
	if secret == "" {
		return nil, errors.New("pushrelay: SECRET_KEY is required")
	}
	seed, err := hkdf.Key(sha256.New, []byte(secret), nil, instanceKeyInfo, ed25519.SeedSize)
	if err != nil {
		return nil, err
	}
	collapse, err := hkdf.Key(sha256.New, []byte(secret), nil, collapseKeyInfo, 32)
	if err != nil {
		return nil, err
	}
	priv := ed25519.NewKeyFromSeed(seed)
	return &Client{
		base:     strings.TrimRight(baseURL, "/"),
		priv:     priv,
		instance: InstanceID(priv.Public().(ed25519.PublicKey)),
		collapse: collapse,
		http:     &http.Client{Timeout: 30 * time.Second},
		now:      time.Now,
	}, nil
}

// InstanceID is the id the relay knows this server by (for the operator:
// it is what the relay would revoke).
func (c *Client) InstanceID() string { return c.instance }

// SendNotification sends the relay's placeholder alert with the payload
// sealed under the device's own key, when it registered one.
func (c *Client) SendNotification(ctx context.Context, device models.DeviceToken, payload string) error {
	req := PushRequest{
		Kind:     KindAlert,
		Platform: device.Platform,
		Token:    device.Token,
		Lang:     placeholderLanguage(device.Language),
		Collapse: c.opaque(push.CollapseKey(payload)),
	}
	if len(device.RelayKey) == 32 {
		if sealed, err := Seal(device.RelayKey, []byte(payload)); err == nil && len(sealed) <= MaxCiphertext {
			req.Ciphertext = sealed
		}
	}
	return c.send(ctx, req)
}

// SendWidgetRefresh sends the silent widget refresh.
func (c *Client) SendWidgetRefresh(ctx context.Context, device models.DeviceToken, groupID uuid.UUID) error {
	return c.send(ctx, PushRequest{
		Kind:     KindRefresh,
		Platform: device.Platform,
		Token:    device.Token,
		Collapse: c.opaque("widgets:" + groupID.String()),
	})
}

// SendWidgetPush sends the iOS 26 WidgetKit push to a widget push token.
func (c *Client) SendWidgetPush(ctx context.Context, token string) error {
	err := c.send(ctx, PushRequest{Kind: KindWidgetKit, Platform: "ios", Token: token})
	if errors.Is(err, push.ErrDeviceUnregistered) {
		return push.ErrAPNSUnregistered
	}
	return err
}

// opaque turns a collapse key (which names an entity) into an id the relay
// cannot read anything from.
func (c *Client) opaque(key string) string {
	if key == "" {
		return ""
	}
	mac := hmac.New(sha256.New, c.collapse)
	mac.Write([]byte(key))
	return hex.EncodeToString(mac.Sum(nil)[:16])
}

// placeholderLanguage maps an app language ("de", "de-AT") to one the relay
// has a placeholder in, or "" for its default.
func placeholderLanguage(lang string) string {
	lang = strings.ToLower(lang)
	if i := strings.IndexAny(lang, "-_"); i >= 0 {
		lang = lang[:i]
	}
	if _, ok := placeholders[lang]; ok {
		return lang
	}
	return ""
}

// send registers if needed and posts one push. It tries once more after a
// network error or a 503, and registers again once if the relay has
// forgotten this instance. A retry after a network error keeps the request's
// id: the relay may have delivered it and only the answer was lost, and it
// refuses the same id twice instead of delivering again.
func (c *Client) send(ctx context.Context, req PushRequest) error {
	err := c.deliver(ctx, req)
	news := err
	if errors.Is(err, push.ErrDeviceUnregistered) {
		news = nil
	}
	watch.Note(watch.PushRelay, news)
	return err
}

// Watch asks the relay whether it is there, now and then. Nothing is pushed.
func (c *Client) Watch() {
	watch.Here().InUse(watch.PushRelay, 30*time.Minute, func(ctx context.Context) error {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.base+"/healthz", nil)
		if err != nil {
			return err
		}
		resp, err := c.http.Do(req)
		if err != nil {
			return err
		}
		_ = resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			return watch.As(watch.Unreachable, fmt.Errorf("push relay: HTTP %d", resp.StatusCode))
		}
		return nil
	})
}

func (c *Client) deliver(ctx context.Context, req PushRequest) error {
	if err := c.ensureRegistered(ctx); err != nil {
		return err
	}
	req.ID = randomID()
	for attempt := 0; ; attempt++ {
		status, code, err := c.post(ctx, req)
		retry := attempt == 0
		switch {
		case err != nil:
			if retry && ctx.Err() == nil {
				continue
			}
			return fmt.Errorf("push relay: %w", err)
		case status/100 == 2:
			return nil
		case status == http.StatusConflict && code == CodeReplayed && attempt > 0:
			return nil
		case status == http.StatusGone:
			return fmt.Errorf("push relay: %w", push.ErrDeviceUnregistered)
		case status == http.StatusUnauthorized && code == CodeUnknownInstance && retry:
			c.mu.Lock()
			c.registered = false
			c.mu.Unlock()
			if err := c.ensureRegistered(ctx); err != nil {
				return err
			}
			continue
		case status == http.StatusServiceUnavailable && retry:
			// The relay may have taken the id before the provider failed.
			req.ID = randomID()
			continue
		case status == http.StatusServiceUnavailable, status == http.StatusTooManyRequests:
			return watch.As(watch.HTTPKind(status), fmt.Errorf("push relay: HTTP %d %s: %w", status, code, push.ErrProviderUnavailable))
		case status == http.StatusBadRequest, status == http.StatusRequestEntityTooLarge:
			return watch.As(watch.Recipient, fmt.Errorf("push relay: HTTP %d %s", status, code))
		default:
			return watch.As(watch.HTTPKind(status), fmt.Errorf("push relay: HTTP %d %s", status, code))
		}
	}
}

func (c *Client) ensureRegistered(ctx context.Context) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.registered {
		return nil
	}
	body, err := json.Marshal(RegisterRequest{PublicKey: encodeKey(c.priv.Public().(ed25519.PublicKey))})
	if err != nil {
		return err
	}
	httpReq, err := http.NewRequestWithContext(ctx, http.MethodPost, c.base+PathRegister, bytes.NewReader(body))
	if err != nil {
		return err
	}
	httpReq.Header.Set("Content-Type", "application/json")
	resp, err := c.http.Do(httpReq)
	if err != nil {
		return fmt.Errorf("push relay: register: %w", err)
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 4<<10))
	if resp.StatusCode != http.StatusOK {
		return watch.As(watch.HTTPKind(resp.StatusCode), fmt.Errorf("push relay: register: HTTP %d %s", resp.StatusCode, errorCodeOf(raw)))
	}
	var out RegisterResponse
	if err := json.Unmarshal(raw, &out); err != nil || out.InstanceID != c.instance {
		return errors.New("push relay: register: unexpected answer")
	}
	c.registered = true
	return nil
}

func (c *Client) post(ctx context.Context, req PushRequest) (int, string, error) {
	body, err := json.Marshal(req)
	if err != nil {
		return 0, "", err
	}
	unix := c.now().Unix()
	httpReq, err := http.NewRequestWithContext(ctx, http.MethodPost, c.base+PathPush, bytes.NewReader(body))
	if err != nil {
		return 0, "", err
	}
	httpReq.Header.Set("Content-Type", "application/json")
	httpReq.Header.Set(HeaderInstance, c.instance)
	httpReq.Header.Set(HeaderKey, encodeKey(c.priv.Public().(ed25519.PublicKey)))
	httpReq.Header.Set(HeaderTimestamp, strconv.FormatInt(unix, 10))
	httpReq.Header.Set(HeaderSignature, base64.RawURLEncoding.EncodeToString(ed25519.Sign(c.priv, signingInput(PathPush, unix, body))))
	resp, err := c.http.Do(httpReq)
	if err != nil {
		return 0, "", err
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 4<<10))
	return resp.StatusCode, errorCodeOf(raw), nil
}

func errorCodeOf(raw []byte) string {
	var body errorBody
	_ = json.Unmarshal(raw, &body)
	return body.Error
}

func randomID() string {
	b := make([]byte, 18)
	_, _ = rand.Read(b)
	return base64.RawURLEncoding.EncodeToString(b)
}

// Seal encrypts a notification for one device: AES-256-GCM under the
// device's 32-byte key with a random 12-byte nonce, no additional data,
// sent as standard base64 of nonce || ciphertext || tag. The app opens it
// with the key it generated (contracts/push-relay.md).
func Seal(key, plaintext []byte) (string, error) {
	aead, err := deviceAEAD(key)
	if err != nil {
		return "", err
	}
	nonce := make([]byte, aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(aead.Seal(nonce, nonce, plaintext, nil)), nil
}

// Open reverses Seal.
func Open(key []byte, sealed string) ([]byte, error) {
	aead, err := deviceAEAD(key)
	if err != nil {
		return nil, err
	}
	blob, err := base64.StdEncoding.DecodeString(sealed)
	if err != nil || len(blob) < aead.NonceSize() {
		return nil, errors.New("pushrelay: malformed ciphertext")
	}
	n := aead.NonceSize()
	return aead.Open(nil, blob[:n], blob[n:], nil)
}

func deviceAEAD(key []byte) (cipher.AEAD, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}
