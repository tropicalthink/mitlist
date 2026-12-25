package pushrelay

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services/push"
)

// fakeProvider records what the relay hands to FCM and APNs and answers
// with err.
type fakeProvider struct {
	mu        sync.Mutex
	fcm       []push.FCMMessage
	widgetKit []string
	err       error
}

func (p *fakeProvider) SendFCM(_ context.Context, msg push.FCMMessage) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.fcm = append(p.fcm, msg)
	return p.err
}

func (p *fakeProvider) SendWidgetKit(_ context.Context, token string) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.widgetKit = append(p.widgetKit, token)
	return p.err
}

func (p *fakeProvider) sent() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.fcm) + len(p.widgetKit)
}

type clock struct{ t time.Time }

func (c *clock) now() time.Time      { return c.t }
func (c *clock) add(d time.Duration) { c.t = c.t.Add(d) }

type relay struct {
	t        *testing.T
	srv      *Server
	handler  http.Handler
	provider *fakeProvider
	clock    *clock
	logs     *bytes.Buffer
	priv     ed25519.PrivateKey
	instance string
}

func newRelay(t *testing.T, mutate func(*Config)) *relay {
	t.Helper()
	r := &relay{t: t, provider: &fakeProvider{}, clock: &clock{t: time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)}, logs: &bytes.Buffer{}}
	cfg := Config{
		DataDir:  t.TempDir(),
		Provider: r.provider,
		Log:      slog.New(slog.NewTextHandler(r.logs, &slog.HandlerOptions{Level: slog.LevelDebug})),
		Limits:   DefaultLimits(),
		Now:      r.clock.now,
	}
	if mutate != nil {
		mutate(&cfg)
	}
	srv, err := NewServer(cfg)
	require.NoError(t, err)
	r.srv, r.handler = srv, srv.Handler()
	_, r.priv, err = ed25519.GenerateKey(rand.Reader)
	require.NoError(t, err)
	r.instance = r.register(r.priv.Public().(ed25519.PublicKey))
	return r
}

func (r *relay) register(pub ed25519.PublicKey) string {
	r.t.Helper()
	rec := r.do(registerRequest(pub))
	require.Equal(r.t, http.StatusOK, rec.Code, rec.Body.String())
	var resp RegisterResponse
	require.NoError(r.t, json.Unmarshal(rec.Body.Bytes(), &resp))
	return resp.InstanceID
}

func registerRequest(pub ed25519.PublicKey) *http.Request {
	body, _ := json.Marshal(RegisterRequest{PublicKey: base64.RawURLEncoding.EncodeToString(pub)})
	req := httptest.NewRequest(http.MethodPost, PathRegister, bytes.NewReader(body))
	req.RemoteAddr = "203.0.113.7:4000"
	return req
}

func (r *relay) do(req *http.Request) *httptest.ResponseRecorder {
	rec := httptest.NewRecorder()
	r.handler.ServeHTTP(rec, req)
	return rec
}

// signed builds a push request the way an instance sends it.
func signed(priv ed25519.PrivateKey, instance string, at time.Time, body []byte) *http.Request {
	req := httptest.NewRequest(http.MethodPost, PathPush, bytes.NewReader(body))
	req.Header.Set(HeaderInstance, instance)
	req.Header.Set(HeaderTimestamp, strconv.FormatInt(at.Unix(), 10))
	req.Header.Set(HeaderSignature, base64.RawURLEncoding.EncodeToString(ed25519.Sign(priv, signingInput(PathPush, at.Unix(), body))))
	return req
}

var ids int

func newID() string {
	ids++
	return fmt.Sprintf("request-id-%08d", ids)
}

func (r *relay) push(p PushRequest) *httptest.ResponseRecorder {
	r.t.Helper()
	if p.ID == "" {
		p.ID = newID()
	}
	body, err := json.Marshal(p)
	require.NoError(r.t, err)
	return r.do(signed(r.priv, r.instance, r.clock.now(), body))
}

func alert(token string) PushRequest {
	return PushRequest{Kind: KindAlert, Platform: "android", Token: token}
}

func errorCode(t *testing.T, rec *httptest.ResponseRecorder) string {
	t.Helper()
	var body errorBody
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &body), rec.Body.String())
	return body.Error
}

func TestRegister_IsIdempotentAndSurvivesARestart(t *testing.T) {
	dir := t.TempDir()
	r := newRelay(t, func(c *Config) { c.DataDir = dir })
	pub := r.priv.Public().(ed25519.PublicKey)

	require.Equal(t, r.instance, r.register(pub), "the same key is the same instance")
	require.Equal(t, InstanceID(pub), r.instance)
	require.Equal(t, 1, r.srv.Instances())

	restarted, err := NewServer(Config{DataDir: dir, Provider: r.provider, Limits: DefaultLimits(), Now: r.clock.now, Log: slog.New(slog.NewTextHandler(r.logs, nil))})
	require.NoError(t, err)
	r.handler = restarted.Handler()
	require.Equal(t, http.StatusNoContent, r.push(alert("device-a")).Code, "a restarted relay still knows the instance")
}

func TestRegister_RefusesBadKeysFullStoresAndFloods(t *testing.T) {
	r := newRelay(t, func(c *Config) {
		c.Limits.MaxInstances = 2
		c.Limits.RegisterPerHour = 3
	})
	bad := httptest.NewRequest(http.MethodPost, PathRegister, bytes.NewReader([]byte(`{"public_key":"c2hvcnQ"}`)))
	rec := r.do(bad)
	require.Equal(t, http.StatusBadRequest, rec.Code)

	second, _, _ := ed25519.GenerateKey(rand.Reader)
	third, _, _ := ed25519.GenerateKey(rand.Reader)
	require.Equal(t, http.StatusOK, r.do(registerRequest(second)).Code)
	rec = r.do(registerRequest(third))
	require.Equal(t, http.StatusServiceUnavailable, rec.Code, "the store holds two instances")
	require.Equal(t, CodeFull, errorCode(t, rec))

	// Four registrations from one address in the hour: the fourth waits.
	rec = r.do(registerRequest(second))
	require.Equal(t, http.StatusTooManyRequests, rec.Code)
	require.NotEmpty(t, rec.Header().Get("Retry-After"))
}

func TestRegister_OneIPv6NetworkSharesOneAllowance(t *testing.T) {
	r := newRelay(t, func(c *Config) { c.Limits.RegisterPerHour = 3 })
	from := func(addr string) int {
		pub, _, _ := ed25519.GenerateKey(rand.Reader)
		req := registerRequest(pub)
		req.RemoteAddr = addr
		return r.do(req).Code
	}
	// A host holds a whole /64: each of its addresses is the same client.
	for _, addr := range []string{"[2001:db8:1:2::1]:4000", "[2001:db8:1:2::2]:4000", "[2001:db8:1:2:a::3]:4000"} {
		require.Equal(t, http.StatusOK, from(addr), addr)
	}
	require.Equal(t, http.StatusTooManyRequests, from("[2001:db8:1:2:ffff:ffff:ffff:9]:4000"))
	require.Equal(t, http.StatusOK, from("[2001:db8:1:3::1]:4000"), "another network has its own allowance")
}

// Behind a proxy every request comes from the proxy: the allowance follows
// the address the proxy names, and nobody else's header counts.
func TestRegister_AllowanceFollowsTheProxysHeader(t *testing.T) {
	r := newRelay(t, func(c *Config) {
		c.Limits.RegisterPerHour = 1
		c.ClientIPHeader = "CF-Connecting-IP"
	})
	from := func(header, addr string) int {
		pub, _, _ := ed25519.GenerateKey(rand.Reader)
		req := registerRequest(pub)
		req.Header.Set(header, addr)
		return r.do(req).Code
	}
	require.Equal(t, http.StatusOK, from("CF-Connecting-IP", "198.51.100.1"))
	require.Equal(t, http.StatusOK, from("CF-Connecting-IP", "198.51.100.2"))
	require.Equal(t, http.StatusTooManyRequests, from("CF-Connecting-IP", "198.51.100.1"))
	require.Equal(t, http.StatusTooManyRequests, from("X-Real-IP", "198.51.100.3"), "counted as the proxy, whose allowance newRelay spent")
}

// A push that brings its instance's key makes the instance known, but only
// when it is that instance's key and the push is signed with it.
func TestPush_WithItsKeyNeedsNoRegistration(t *testing.T) {
	r := newRelay(t, nil)
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	require.NoError(t, err)
	send := func(signer ed25519.PrivateKey, key ed25519.PublicKey) *httptest.ResponseRecorder {
		p := alert("device-a")
		p.ID = newID()
		body, err := json.Marshal(p)
		require.NoError(t, err)
		req := signed(signer, InstanceID(pub), r.clock.now(), body)
		if key != nil {
			req.Header.Set(HeaderKey, encodeKey(key))
		}
		return r.do(req)
	}
	require.Equal(t, CodeUnknownInstance, errorCode(t, send(priv, nil)))
	require.Equal(t, CodeUnknownInstance, errorCode(t, send(r.priv, r.priv.Public().(ed25519.PublicKey))), "another instance's key")
	require.Equal(t, CodeBadSignature, errorCode(t, send(r.priv, pub)), "signed by someone else")
	require.Equal(t, 1, r.srv.Instances(), "none of these registered anything")

	require.Equal(t, http.StatusNoContent, send(priv, pub).Code)
	require.Equal(t, 2, r.srv.Instances())
	require.Equal(t, http.StatusNoContent, send(priv, nil).Code, "known from now on")
}

func TestPush_AlertShowsOnlyThePlaceholder(t *testing.T) {
	r := newRelay(t, nil)
	rec := r.push(PushRequest{Kind: KindAlert, Platform: "ios", Token: "device-a", Lang: "de", Ciphertext: "c2VhbGVk", Collapse: "0123abcd"})
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())

	require.Len(t, r.provider.fcm, 1)
	encoded, err := json.Marshal(r.provider.fcm[0])
	require.NoError(t, err)
	require.JSONEq(t, `{"message":{
		"token":"device-a",
		"notification":{"title":"","body":"Neues in deinem Haushalt"},
		"data":{"type":"relay","c":"c2VhbGVk"},
		"android":{"collapse_key":"0123abcd","notification":{"tag":"0123abcd"}},
		"apns":{"headers":{"apns-collapse-id":"0123abcd"},"payload":{"aps":{"mutable-content":1}}}
	}}`, string(encoded))
}

func TestPush_AlertWithoutCiphertextOrLanguage(t *testing.T) {
	r := newRelay(t, nil)
	require.Equal(t, http.StatusNoContent, r.push(alert("device-a")).Code)
	encoded, err := json.Marshal(r.provider.fcm[0])
	require.NoError(t, err)
	require.JSONEq(t, `{"message":{
		"token":"device-a",
		"notification":{"title":"","body":"New activity in your household"},
		"data":{"type":"relay"}
	}}`, string(encoded))
}

func TestPush_RefreshIsSilent(t *testing.T) {
	r := newRelay(t, nil)
	rec := r.push(PushRequest{Kind: KindRefresh, Platform: "android", Token: "device-a", Collapse: "w1"})
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	encoded, err := json.Marshal(r.provider.fcm[0])
	require.NoError(t, err)
	require.JSONEq(t, `{"message":{
		"token":"device-a",
		"data":{"type":"widget_refresh"},
		"android":{"collapse_key":"w1","priority":"normal"},
		"apns":{
			"headers":{"apns-push-type":"background","apns-priority":"5","apns-collapse-id":"w1"},
			"payload":{"aps":{"content-available":1}}
		}
	}}`, string(encoded))
}

func TestPush_WidgetKitGoesToAPNs(t *testing.T) {
	r := newRelay(t, nil)
	rec := r.push(PushRequest{Kind: KindWidgetKit, Platform: "ios", Token: "a1b2c3"})
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	require.Equal(t, []string{"a1b2c3"}, r.provider.widgetKit)
	require.Empty(t, r.provider.fcm)
}

func TestPush_Refusals(t *testing.T) {
	r := newRelay(t, func(c *Config) { c.Revoked = []string{"revoked-instance"} })
	body, _ := json.Marshal(PushRequest{ID: newID(), Kind: KindAlert, Platform: "android", Token: "device-a"})
	_, stranger, _ := ed25519.GenerateKey(rand.Reader)

	cases := []struct {
		name   string
		req    func() *http.Request
		status int
		code   string
	}{
		{"unknown instance", func() *http.Request { return signed(stranger, "nobody", r.clock.now(), body) }, 401, CodeUnknownInstance},
		{"revoked instance", func() *http.Request { return signed(r.priv, "revoked-instance", r.clock.now(), body) }, 403, CodeRevoked},
		{"signed by another key", func() *http.Request { return signed(stranger, r.instance, r.clock.now(), body) }, 401, CodeBadSignature},
		{"body changed after signing", func() *http.Request {
			req := signed(r.priv, r.instance, r.clock.now(), body)
			tampered := bytes.Replace(body, []byte("device-a"), []byte("device-b"), 1)
			return signed2(req, tampered)
		}, 401, CodeBadSignature},
		{"old timestamp", func() *http.Request { return signed(r.priv, r.instance, r.clock.now().Add(-6*time.Minute), body) }, 401, CodeStale},
		{"token that could change the APNs path", func() *http.Request {
			return r.signedBody(PushRequest{ID: newID(), Kind: KindWidgetKit, Platform: "ios", Token: "abc/../x"})
		}, 400, CodeInvalid},
		{"WidgetKit to android", func() *http.Request {
			return r.signedBody(PushRequest{ID: newID(), Kind: KindWidgetKit, Platform: "android", Token: "abc"})
		}, 400, CodeInvalid},
		{"ciphertext on a silent refresh", func() *http.Request {
			return r.signedBody(PushRequest{ID: newID(), Kind: KindRefresh, Platform: "ios", Token: "abc", Ciphertext: "c2VhbGVk"})
		}, 400, CodeInvalid},
		{"unknown language", func() *http.Request {
			return r.signedBody(PushRequest{ID: newID(), Kind: KindAlert, Platform: "ios", Token: "abc", Lang: "xx"})
		}, 400, CodeInvalid},
		{"short request id", func() *http.Request {
			return r.signedBody(PushRequest{ID: "short", Kind: KindAlert, Platform: "ios", Token: "abc"})
		}, 400, CodeInvalid},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := r.do(tc.req())
			require.Equal(t, tc.status, rec.Code, rec.Body.String())
			require.Equal(t, tc.code, errorCode(t, rec))
		})
	}
	require.Zero(t, r.provider.sent(), "nothing refused reached a provider")
}

// signed2 swaps the body of an already signed request.
func signed2(req *http.Request, body []byte) *http.Request {
	out := httptest.NewRequest(http.MethodPost, PathPush, bytes.NewReader(body))
	out.Header = req.Header.Clone()
	return out
}

func (r *relay) signedBody(p PushRequest) *http.Request {
	body, _ := json.Marshal(p)
	return signed(r.priv, r.instance, r.clock.now(), body)
}

func TestPush_ReplayedRequestIsRefused(t *testing.T) {
	r := newRelay(t, nil)
	body, _ := json.Marshal(PushRequest{ID: newID(), Kind: KindAlert, Platform: "ios", Token: "device-a"})
	require.Equal(t, http.StatusNoContent, r.do(signed(r.priv, r.instance, r.clock.now(), body)).Code)
	again := r.do(signed(r.priv, r.instance, r.clock.now(), body))
	require.Equal(t, http.StatusConflict, again.Code)
	require.Equal(t, CodeReplayed, errorCode(t, again))
	require.Equal(t, 1, r.provider.sent())
}

func TestPush_RateLimitsEachDevice(t *testing.T) {
	r := newRelay(t, func(c *Config) {
		c.Limits.TokenBurst = 2
		c.Limits.TokenPerMinute = 1
	})
	require.Equal(t, http.StatusNoContent, r.push(alert("device-a")).Code)
	require.Equal(t, http.StatusNoContent, r.push(alert("device-a")).Code)
	limited := r.push(alert("device-a"))
	require.Equal(t, http.StatusTooManyRequests, limited.Code)
	wait, err := strconv.Atoi(limited.Header().Get("Retry-After"))
	require.NoError(t, err)
	require.InDelta(t, 60, wait, 1, "one push a minute: the next fits in a minute")

	require.Equal(t, http.StatusNoContent, r.push(alert("device-b")).Code, "another phone has its own allowance")
	r.clock.add(time.Minute)
	require.Equal(t, http.StatusNoContent, r.push(alert("device-a")).Code, "a minute later one more fits")
	require.Equal(t, 4, r.provider.sent())
}

func TestPush_RateLimitsEachInstance(t *testing.T) {
	r := newRelay(t, func(c *Config) {
		c.Limits.InstanceBurst = 3
		c.Limits.InstancePerMinute = 60
	})
	for i := range 3 {
		require.Equal(t, http.StatusNoContent, r.push(alert(fmt.Sprintf("device-%d", i))).Code)
	}
	require.Equal(t, http.StatusTooManyRequests, r.push(alert("device-x")).Code)
	r.clock.add(time.Second)
	require.Equal(t, http.StatusNoContent, r.push(alert("device-x")).Code)
}

func TestPush_ProviderOutcomes(t *testing.T) {
	cases := []struct {
		err    error
		status int
		code   string
	}{
		{fmt.Errorf("fcm: %w", push.ErrDeviceUnregistered), http.StatusGone, CodeUnregistered},
		{push.ErrAPNSUnregistered, http.StatusGone, CodeUnregistered},
		{fmt.Errorf("fcm 503: %w", push.ErrProviderUnavailable), http.StatusServiceUnavailable, CodeProviderUnavailable},
		{ErrUnsupported, http.StatusNotImplemented, CodeUnsupported},
		{errors.New("FCM HTTP 400"), http.StatusBadGateway, CodeProviderError},
	}
	for _, tc := range cases {
		t.Run(tc.code, func(t *testing.T) {
			r := newRelay(t, nil)
			r.provider.err = tc.err
			rec := r.push(alert("device-a"))
			require.Equal(t, tc.status, rec.Code)
			require.Equal(t, tc.code, errorCode(t, rec))
		})
	}
}

// The relay's logs never hold a device token or a ciphertext, whatever
// happens to the push: delivered, refused, limited or failed with an error
// whose text carries the provider URL (APNs puts the token in it).
func TestRelayNeverLogsTokensOrCiphertext(t *testing.T) {
	const token = "SECRETdeviceTOKEN0123456789"
	const ciphertext = "U0VDUkVUY2lwaGVydGV4dA=="
	r := newRelay(t, func(c *Config) { c.Limits.TokenBurst = 2 })
	full := PushRequest{Kind: KindAlert, Platform: "ios", Token: token, Ciphertext: ciphertext}

	r.push(full)
	r.provider.err = &url.Error{Op: "Post", URL: "https://api.push.apple.com/3/device/" + token, Err: errors.New("connection reset")}
	r.push(PushRequest{Kind: KindWidgetKit, Platform: "ios", Token: token})
	r.provider.err = fmt.Errorf("fcm 503: %w", push.ErrProviderUnavailable)
	r.push(full)
	r.push(full)
	r.push(PushRequest{Kind: KindRefresh, Platform: "ios", Token: token, Ciphertext: ciphertext})

	logs := r.logs.String()
	require.Contains(t, logs, "connection reset", "the failure itself is logged")
	require.NotContains(t, logs, token)
	require.NotContains(t, logs, ciphertext)
}

func TestInstance_ForgottenAfter90DaysWithoutAPush(t *testing.T) {
	dir := t.TempDir()
	r := newRelay(t, func(c *Config) { c.DataDir = dir })
	_, activePriv, _ := ed25519.GenerateKey(rand.Reader)
	active := r.register(activePriv.Public().(ed25519.PublicKey))
	silentPub, _, _ := ed25519.GenerateKey(rand.Reader)
	r.register(silentPub)
	pushAs := func(priv ed25519.PrivateKey, instance string) *httptest.ResponseRecorder {
		body, _ := json.Marshal(PushRequest{ID: newID(), Kind: KindAlert, Platform: "android", Token: "device-" + instance[:8]})
		return r.do(signed(priv, instance, r.clock.now(), body))
	}

	require.Equal(t, http.StatusNoContent, pushAs(r.priv, r.instance).Code)
	require.Equal(t, http.StatusNoContent, pushAs(activePriv, active).Code)
	r.clock.add(60 * 24 * time.Hour)
	require.Equal(t, http.StatusNoContent, pushAs(activePriv, active).Code)
	r.clock.add(31 * 24 * time.Hour)

	idle := pushAs(r.priv, r.instance)
	require.Equal(t, http.StatusUnauthorized, idle.Code, "no push for 91 days")
	require.Equal(t, CodeUnknownInstance, errorCode(t, idle))
	require.Equal(t, http.StatusNoContent, pushAs(activePriv, active).Code, "pushed 31 days ago")

	restarted, err := NewServer(Config{DataDir: dir, Provider: r.provider, Limits: DefaultLimits(), Now: r.clock.now})
	require.NoError(t, err)
	require.Equal(t, 1, restarted.Instances(), "the idle and the never-used instance are gone from the store")

	require.Equal(t, r.instance, r.register(r.priv.Public().(ed25519.PublicKey)), "a forgotten instance registers again")
	require.Equal(t, http.StatusNoContent, pushAs(r.priv, r.instance).Code)
}

func TestPush_ARateLimitedRequestCanBeSentAgain(t *testing.T) {
	r := newRelay(t, func(c *Config) {
		c.Limits.TokenBurst = 1
		c.Limits.TokenPerMinute = 60
	})
	require.Equal(t, http.StatusNoContent, r.push(alert("device-a")).Code)
	body, _ := json.Marshal(PushRequest{ID: newID(), Kind: KindAlert, Platform: "android", Token: "device-a"})
	require.Equal(t, http.StatusTooManyRequests, r.do(signed(r.priv, r.instance, r.clock.now(), body)).Code)
	r.clock.add(2 * time.Second)
	rec := r.do(signed(r.priv, r.instance, r.clock.now(), body))
	require.Equal(t, http.StatusNoContent, rec.Code, "the refused request was never delivered: "+rec.Body.String())
	require.Equal(t, 2, r.provider.sent())
}

func TestInstance_NeverUsedIsForgottenAfterADay(t *testing.T) {
	r := newRelay(t, nil)
	r.clock.add(25 * time.Hour)
	rec := r.push(alert("device-a"))
	require.Equal(t, http.StatusUnauthorized, rec.Code, "registered a day ago and never delivered a push")
	require.Equal(t, CodeUnknownInstance, errorCode(t, rec))
}
