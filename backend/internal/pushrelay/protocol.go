// Package pushrelay is the push relay: a small service the project runs
// with the official FCM and APNs credentials, so a self-hosted server can
// reach the store builds of the app (plans/056 2c). It holds the
// wire protocol, the relay server and the client a self-hosted API uses.
//
// What the relay learns about a push: the instance that sent it, the device
// token, the kind, a language for the placeholder text and the size of an
// opaque ciphertext. Never the notification text, the account or the
// household. It logs none of the tokens or ciphertexts.
package pushrelay

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"time"
)

// Routes and headers.
const (
	PathRegister = "/v1/instances"
	PathPush     = "/v1/push"

	HeaderInstance  = "X-Mitlist-Relay-Instance"
	HeaderTimestamp = "X-Mitlist-Relay-Timestamp"
	HeaderSignature = "X-Mitlist-Relay-Signature"
	// HeaderKey is the instance's public key (as in RegisterRequest). With it
	// a relay that never heard of the instance takes the push all the same:
	// several relays can stand behind one address. Servers up to 1.2.0 send
	// none and register again.
	HeaderKey = "X-Mitlist-Relay-Key"
)

// MaxSkew is how far a request's timestamp may be from the relay's clock.
const MaxSkew = 5 * time.Minute

// MaxCiphertext caps the base64 ciphertext so the FCM data block stays well
// under its 4 KB limit.
const MaxCiphertext = 3000

const maxBody = 8 << 10

// Kind is what a push does on the device.
type Kind string

const (
	// KindAlert shows the relay's placeholder text and carries the
	// server's encrypted notification for the app to open.
	KindAlert Kind = "alert"
	// KindRefresh is the silent "widgets are stale" push (plans/047 C6).
	KindRefresh Kind = "refresh"
	// KindWidgetKit is the iOS 26 WidgetKit push to a widget push token.
	KindWidgetKit Kind = "widgetkit"
)

// RegisterRequest registers an instance's Ed25519 public key.
type RegisterRequest struct {
	PublicKey string `json:"public_key"` // base64url, no padding
}

// RegisterResponse names the instance id derived from the key.
type RegisterResponse struct {
	InstanceID string `json:"instance_id"`
}

// PushRequest is one push, signed by the instance that sends it.
type PushRequest struct {
	// ID is random per request; the relay refuses an ID it has seen.
	ID       string `json:"id"`
	Kind     Kind   `json:"kind"`
	Platform string `json:"platform"` // "android" or "ios"
	Token    string `json:"token"`
	// Lang picks the placeholder's language (en, de, es, fr, nl).
	Lang string `json:"lang,omitempty"`
	// Ciphertext is the notification sealed with the device's own key
	// (base64 of nonce || AES-256-GCM ciphertext). Alerts only.
	Ciphertext string `json:"ciphertext,omitempty"`
	// Collapse is an opaque key: a newer push with the same key replaces
	// the older one on the device.
	Collapse string `json:"collapse,omitempty"`
}

// Error codes in a refusal's {"error": code} body.
const (
	CodeInvalid             = "invalid"
	CodeUnknownInstance     = "unknown_instance"
	CodeRevoked             = "revoked"
	CodeBadSignature        = "bad_signature"
	CodeStale               = "stale"
	CodeReplayed            = "replayed"
	CodeRateLimited         = "rate_limited"
	CodeUnregistered        = "unregistered"
	CodeProviderUnavailable = "provider_unavailable"
	CodeProviderError       = "provider_error"
	CodeUnsupported         = "unsupported"
	CodeFull                = "full"
)

type errorBody struct {
	Error string `json:"error"`
}

// InstanceID is derived from the public key, so registering is idempotent
// and needs nothing stored on the instance's side.
func InstanceID(pub ed25519.PublicKey) string {
	sum := sha256.Sum256(pub)
	return base64.RawURLEncoding.EncodeToString(sum[:16])
}

func encodeKey(pub ed25519.PublicKey) string { return base64.RawURLEncoding.EncodeToString(pub) }

func decodeKey(s string) (ed25519.PublicKey, bool) {
	pub, err := base64.RawURLEncoding.DecodeString(s)
	return pub, err == nil && len(pub) == ed25519.PublicKeySize
}

// signingInput is what the instance signs: the route, the time and a hash
// of the exact body bytes.
func signingInput(path string, unix int64, body []byte) []byte {
	sum := sha256.Sum256(body)
	return []byte(fmt.Sprintf("mitlist-push-relay-v1\nPOST\n%s\n%d\n%x", path, unix, sum))
}
