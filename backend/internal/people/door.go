package people

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// The way in for Staffroom. Every request is signed with an Ed25519 key only
// its Worker holds; this server knows the public half (STAFFROOM_PUBLIC_KEY),
// so nothing that leaks from here opens the door. No session, cookie or
// integration credential means anything on these routes.
//
// What is signed (signedText), one per line: the version, the host it is
// for, the method, the path, the query, the body's SHA-256, the time, a
// one-time number and who in Staffroom asks. contracts/people-door.json holds
// a signed example both sides are tested against.
const (
	doorVersion = "staffroom-people-v1"

	headerTime      = "X-Staffroom-Time"
	headerNonce     = "X-Staffroom-Nonce"
	headerAsker     = "X-Staffroom-Asker"
	headerSignature = "X-Staffroom-Signature"

	// doorWindow is how far the two clocks may be apart. A one-time number is
	// remembered for longer than any request with it could be accepted.
	doorWindow = time.Minute
	nonceKept  = 5 * time.Minute

	maxAsk = 8 << 10
)

type door struct {
	keys []ed25519.PublicKey
	// host is the one these requests must be meant for: a request signed for
	// a test server opens no other.
	host string
	db   repositories.DBTX
	now  func() time.Time
}

func signedText(host, method, path, query string, body []byte, at, nonce, asker string) []byte {
	sum := sha256.Sum256(body)
	return []byte(strings.Join([]string{doorVersion, host, method, path, query, hex.EncodeToString(sum[:]), at, nonce, asker}, "\n"))
}

var (
	nonceShape = regexp.MustCompile(`^[A-Za-z0-9_-]{22,64}$`)
	askerShape = regexp.MustCompile(`^[^\s@]{1,64}@[^\s@]{1,190}$`)
)

type askerKey struct{}

func askerOf(ctx context.Context) string {
	asker, _ := ctx.Value(askerKey{}).(string)
	return asker
}

// guard lets a request through once, if Staffroom signed it for this server
// within the last minute. Every refusal is the same 401; why is in the log.
func (d *door) guard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Said before anything else, so that errors are not kept either.
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Referrer-Policy", "no-referrer")

		body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxAsk))
		if err != nil {
			refuse(w, "body too large or cut off")
			return
		}
		asker := r.Header.Get(headerAsker)
		nonce := r.Header.Get(headerNonce)
		if why := d.check(r, body, asker, nonce); why != "" {
			refuse(w, why)
			return
		}
		// Only a signed request gets this far, so nobody else can fill the
		// table. Both servers share it.
		tag, err := d.db.Exec(r.Context(), `
			INSERT INTO people_nonces (nonce, expires_at) VALUES ($1, now() + make_interval(secs => $2))
			ON CONFLICT (nonce) DO NOTHING`, nonce, nonceKept.Seconds())
		if err != nil {
			api.RespondError(w, fmt.Errorf("remember request: %w", err))
			return
		}
		if tag.RowsAffected() == 0 {
			refuse(w, "sent before")
			return
		}
		r.Body = io.NopCloser(bytes.NewReader(body))
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), askerKey{}, strings.ToLower(asker))))
	})
}

func (d *door) check(r *http.Request, body []byte, asker, nonce string) (refused string) {
	at := r.Header.Get(headerTime)
	unix, err := strconv.ParseInt(at, 10, 64)
	if err != nil {
		return "no time"
	}
	if d.now().Sub(time.Unix(unix, 0)).Abs() > doorWindow {
		return "time is off by more than a minute"
	}
	if !nonceShape.MatchString(nonce) {
		return "no one-time number"
	}
	if !askerShape.MatchString(asker) {
		return "nobody asks"
	}
	signature, err := base64.RawURLEncoding.DecodeString(r.Header.Get(headerSignature))
	if err != nil || len(signature) != ed25519.SignatureSize {
		return "not signed"
	}
	text := signedText(d.host, r.Method, r.URL.EscapedPath(), r.URL.RawQuery, body, at, nonce, asker)
	for _, key := range d.keys {
		if ed25519.Verify(key, text, signature) {
			return ""
		}
	}
	return "wrong signature (another key, another request, or signed for another server than " + d.host + ")"
}

func refuse(w http.ResponseWriter, why string) {
	log.Warn().Str("reason", why).Msg("people door: refused")
	api.RespondJSON(w, http.StatusUnauthorized, map[string]string{"error": "unauthorized"})
}

// hostOf is the host of this server's public address.
func hostOf(publicAPIURL string) string {
	u, err := url.Parse(publicAPIURL)
	if err != nil {
		return ""
	}
	return strings.ToLower(u.Host)
}
